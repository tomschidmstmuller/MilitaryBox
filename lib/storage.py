#!/usr/bin/env python3
"""KRNL AI JSON storage helper (Python 3 standard library only).

Bash owns the terminal; this helper owns JSON persistence. Writes are atomic,
missing files are created with safe defaults, and unreadable files are backed up
before being reset. Nothing here executes user input.
"""

from __future__ import annotations

import datetime as _dt
import json
import os
import re
import shutil
import sys
import tempfile

DEFAULT_RANKS = [
    {"name": "Recruit", "score": 0},
    {"name": "Private", "score": 100},
    {"name": "Corporal", "score": 300},
    {"name": "Sergeant", "score": 600},
    {"name": "Lieutenant", "score": 1000},
    {"name": "Captain", "score": 1500},
    {"name": "Major", "score": 2100},
    {"name": "Colonel", "score": 2800},
    {"name": "General", "score": 3600},
]

DEFAULT_CONFIG = {
    "history_limit": 500,
    "memory_limit": 500,
    "llm_enabled": False,
    "llm_endpoint": "",
    "llm_model": "",
    "llm_api_key_env": "KRNL_LLM_API_KEY",
    "llm_timeout": 20,
}

STOPWORDS = set("""
about after again all also and any are because been before being but can could
did does doing for from get got had has have her here him his how into its just
like me more most much my not now of on one only or other our out over really
should some tell than that the their them then there these they thing think this
those through to too under until very was were what when where which while who
why will with would you your yours yourself hello hi hey thanks thank please
remember memory know feel feeling good bad sad tired stressed happy okay ok
""".split())


def _now() -> str:
    return _dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S")


def _root() -> str:
    return os.environ.get("KRNL_ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _storage_dir() -> str:
    override = os.environ.get("KRNL_STORAGE_DIR", "").strip()
    return os.path.abspath(override) if override else os.path.join(_root(), "storage")


def _path(name: str) -> str:
    return os.path.join(_storage_dir(), name)


def _one_line(value) -> str:
    return " ".join(str(value if value is not None else "").split())


def _atomic_write(path: str, data) -> None:
    directory = os.path.dirname(path)
    os.makedirs(directory, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".krnl-", suffix=".tmp", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            json.dump(data, handle, ensure_ascii=False, indent=2)
            handle.write("\n")
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def _backup(path: str, reason: str) -> None:
    stamp = _dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    backup = "%s.corrupt-%s-%s" % (path, stamp, os.getpid())
    try:
        shutil.copy2(path, backup)
        detail = "; backup: %s" % os.path.basename(backup)
    except OSError:
        detail = ""
    print("[storage] warning: %s unreadable (%s); using defaults%s"
          % (os.path.basename(path), reason, detail), file=sys.stderr)


def _load(name: str, default, validate) -> object:
    path = _path(name)
    if not os.path.exists(path):
        data = default()
        _atomic_write(path, data)
        return data
    try:
        with open(path, "r", encoding="utf-8") as handle:
            raw = json.load(handle)
        return validate(raw)
    except Exception as exc:
        _backup(path, type(exc).__name__)
        data = default()
        _atomic_write(path, data)
        return data


# ---------------------------------------------------------------------------
# Normalisers
# ---------------------------------------------------------------------------

def _ranks() -> list:
    path = _path("ranks.json")
    if not os.path.exists(path):
        _atomic_write(path, DEFAULT_RANKS)
        return [dict(item) for item in DEFAULT_RANKS]
    try:
        with open(path, "r", encoding="utf-8") as handle:
            raw = json.load(handle)
        out = []
        for item in raw:
            if isinstance(item, dict) and str(item.get("name", "")).strip():
                out.append({"name": str(item["name"]).strip(),
                            "score": max(0, int(item.get("score", 0) or 0))})
        if not out:
            raise ValueError("empty rank table")
        out.sort(key=lambda item: item["score"])
        return out
    except Exception as exc:
        _backup(path, type(exc).__name__)
        _atomic_write(path, DEFAULT_RANKS)
        return [dict(item) for item in DEFAULT_RANKS]


def _rank_for_xp(xp: int, ranks: list) -> str:
    name = ranks[0]["name"]
    for item in ranks:
        if xp >= item["score"]:
            name = item["name"]
        else:
            break
    return name


def _rank_info(xp: int, ranks: list) -> dict:
    index = 0
    for i, item in enumerate(ranks):
        if xp >= item["score"]:
            index = i
        else:
            break
    current = ranks[index]
    if index + 1 < len(ranks):
        nxt = ranks[index + 1]
        next_name, next_xp = nxt["name"], nxt["score"]
        remaining = max(0, next_xp - xp)
        span = max(1, next_xp - current["score"])
        progress = min(100, max(0, int((xp - current["score"]) * 100 / span)))
        at_max = 0
    else:
        next_name, next_xp, remaining, progress, at_max = current["name"], current["score"], 0, 100, 1
    return {
        "rank": current["name"], "next_rank": next_name, "next_xp": next_xp,
        "remaining": remaining, "progress": progress, "index": index,
        "total": len(ranks), "at_max": at_max,
    }


def _default_profile() -> dict:
    now = _now()
    return {
        "name": "Commander", "title": "Commander", "rank": "Recruit",
        "xp": 0, "messages": 0, "stress": 0, "study": "", "goal": "",
        "created": now, "updated": now, "last_seen": now,
    }


def _normalise_profile(raw) -> dict:
    if not isinstance(raw, dict):
        raise ValueError("profile root must be an object")
    data = _default_profile()
    for key in ("name", "title", "study", "goal", "created", "updated", "last_seen"):
        value = raw.get(key, data[key])
        data[key] = _one_line(value) if value is not None else ""
    if not data["name"]:
        data["name"] = "Commander"
    if not data["title"]:
        data["title"] = "Commander"
    for key in ("xp", "messages", "stress"):
        try:
            data[key] = max(0, int(raw.get(key, 0) or 0))
        except (TypeError, ValueError):
            data[key] = 0
    data["rank"] = _rank_for_xp(data["xp"], _ranks())
    return data


def _default_memory() -> dict:
    return {"facts": [], "next_id": 1}


def _normalise_memory(raw) -> dict:
    if isinstance(raw, list):
        facts, claimed_next = raw, 1
    elif isinstance(raw, dict):
        facts, claimed_next = raw.get("facts", []), raw.get("next_id", 1)
    else:
        raise ValueError("memory root must be an object or list")
    if not isinstance(facts, list):
        raise ValueError("memory facts must be a list")
    cleaned, max_id = [], 0
    for item in facts:
        if isinstance(item, str):
            text, rid, created, source = item, 0, "", "legacy"
        elif isinstance(item, dict):
            text = item.get("text", "")
            try:
                rid = int(item.get("id", 0) or 0)
            except (TypeError, ValueError):
                rid = 0
            created = _one_line(item.get("created", ""))
            source = _one_line(item.get("source", "legacy")) or "legacy"
        else:
            continue
        text = _one_line(text)
        if not text:
            continue
        max_id = max(max_id, rid)
        cleaned.append({"id": rid, "text": text, "created": created, "source": source})
    used, next_id = set(), max_id + 1
    for item in cleaned:
        if item["id"] <= 0 or item["id"] in used:
            item["id"] = next_id
            next_id += 1
        used.add(item["id"])
    try:
        claimed_next = int(claimed_next or 1)
    except (TypeError, ValueError):
        claimed_next = 1
    return {"facts": cleaned, "next_id": max(next_id, claimed_next, 1)}


def _default_history() -> dict:
    return {"entries": []}


def _normalise_history(raw) -> dict:
    entries = raw if isinstance(raw, list) else raw.get("entries", []) if isinstance(raw, dict) else None
    if entries is None or not isinstance(entries, list):
        raise ValueError("history entries must be a list")
    out = []
    for item in entries:
        if not isinstance(item, dict):
            continue
        out.append({
            "time": _one_line(item.get("time", "")),
            "user": str(item.get("user", "")),
            "ai": str(item.get("ai", "")),
            "intent": _one_line(item.get("intent", "unknown")) or "unknown",
        })
    return {"entries": out}


def _normalise_config(raw) -> dict:
    if not isinstance(raw, dict):
        raise ValueError("config root must be an object")
    data = dict(DEFAULT_CONFIG)
    for key in ("llm_endpoint", "llm_model", "llm_api_key_env"):
        data[key] = _one_line(raw.get(key, data[key]))
    for key in ("history_limit", "memory_limit", "llm_timeout"):
        try:
            data[key] = max(0, int(raw.get(key, data[key]) or 0))
        except (TypeError, ValueError):
            pass
    value = raw.get("llm_enabled", False)
    data["llm_enabled"] = value if isinstance(value, bool) else str(value).lower() in ("1", "true", "yes", "on")
    return data


def _load_profile() -> dict:
    return _load("profile.json", _default_profile, _normalise_profile)


def _load_memory() -> dict:
    return _load("memory.json", _default_memory, _normalise_memory)


def _load_history() -> dict:
    return _load("history.json", _default_history, _normalise_history)


def _load_config() -> dict:
    return _load("config.json", lambda: dict(DEFAULT_CONFIG), _normalise_config)


# ---------------------------------------------------------------------------
# One-time migration from the legacy Python application (source/)
# ---------------------------------------------------------------------------

def _migrate_legacy() -> None:
    override = os.environ.get("KRNL_STORAGE_DIR", "").strip()
    default = os.path.join(_root(), "storage")
    if override and os.path.abspath(override) != os.path.abspath(default):
        return
    if os.environ.get("KRNL_IMPORT_LEGACY", "1") != "1":
        return
    legacy = os.path.join(_root(), "source")
    profile_path, memory_path, history_path = _path("profile.json"), _path("memory.json"), _path("history.json")

    legacy_user = os.path.join(legacy, "user.json")
    if not os.path.exists(profile_path) and os.path.exists(legacy_user):
        try:
            with open(legacy_user, "r", encoding="utf-8") as handle:
                old = json.load(handle)
            if isinstance(old, dict):
                seed = {
                    "name": old.get("name", "Commander"),
                    "title": "Commander",
                    "xp": old.get("xp", 0),
                    "stress": old.get("stress", 0),
                    "messages": old.get("messages", 0),
                    "study": old.get("study", ""),
                    "goal": old.get("goal", ""),
                }
                data = _normalise_profile(seed)
                data["updated"] = data["last_seen"] = _now()
                _atomic_write(profile_path, data)
        except Exception:
            pass

    legacy_memory = os.path.join(legacy, "memory.json")
    if os.path.exists(legacy_memory):
        try:
            with open(legacy_memory, "r", encoding="utf-8") as handle:
                old = json.load(handle)
        except Exception:
            old = {}
        if not os.path.exists(memory_path) and isinstance(old, dict) and old.get("facts"):
            _atomic_write(memory_path, _normalise_memory({"facts": old.get("facts", [])}))
        log = old.get("conversation_log", []) if isinstance(old, dict) else []
        if not os.path.exists(history_path) and isinstance(log, list) and log:
            entries = []
            for item in log:
                if isinstance(item, dict):
                    entries.append({
                        "time": _one_line(item.get("time", "")),
                        "user": str(item.get("user", "")),
                        "ai": str(item.get("ai", "")),
                        "intent": "legacy",
                    })
            _atomic_write(history_path, _normalise_history({"entries": entries}))


# ---------------------------------------------------------------------------
# Memory commands
# ---------------------------------------------------------------------------

def _fact_line(item: dict) -> str:
    return "%s\t%s\t%s" % (item.get("id", 0), _one_line(item.get("created", "")) or "-",
                           _one_line(item.get("text", "")))


def cmd_init(args) -> int:
    os.makedirs(_storage_dir(), exist_ok=True)
    _migrate_legacy()
    _ranks()
    profile = _load_profile()
    profile["last_seen"] = _now()
    _atomic_write(_path("profile.json"), profile)
    _load_memory()
    _load_history()
    _load_config()
    return 0


def cmd_memory_add(args) -> int:
    if not args:
        print("[storage] error: memory-add needs text", file=sys.stderr)
        return 2
    text = _one_line(args[0])
    source = _one_line(args[1]) if len(args) > 1 else "command"
    if not text:
        print("[storage] error: empty memory", file=sys.stderr)
        return 2
    data = _load_memory()
    config = _load_config()
    limit = int(config.get("memory_limit", 0) or 0)
    lowered = text.casefold()
    for item in data["facts"]:
        if item["text"].casefold() == lowered:
            print("id=%s" % item["id"])
            print("count=%s" % len(data["facts"]))
            print("duplicate=1")
            return 0
    if limit and len(data["facts"]) >= limit:
        print("[storage] error: memory limit reached (%s); forget something first" % limit, file=sys.stderr)
        return 3
    rid = max(int(data.get("next_id", 1) or 1), 1)
    while any(item["id"] == rid for item in data["facts"]):
        rid += 1
    item = {"id": rid, "text": text, "created": _now(), "source": source or "command"}
    data["facts"].append(item)
    data["next_id"] = rid + 1
    _atomic_write(_path("memory.json"), data)
    print("id=%s" % rid)
    print("count=%s" % len(data["facts"]))
    print("duplicate=0")
    return 0


def cmd_memory_list(args) -> int:
    data = _load_memory()
    for item in data["facts"]:
        print(_fact_line(item))
    return 0


def cmd_memory_count(args) -> int:
    print(len(_load_memory()["facts"]))
    return 0


def cmd_memory_forget(args) -> int:
    if not args:
        print("[storage] error: memory-forget needs an id", file=sys.stderr)
        return 2
    data = _load_memory()
    wanted = args[0].strip().lower()
    victim = None
    if wanted == "last" and data["facts"]:
        victim = data["facts"][-1]
    else:
        try:
            number = int(wanted.lstrip("#"))
        except ValueError:
            number = -1
        for item in data["facts"]:
            if item["id"] == number:
                victim = item
                break
    if victim is None:
        print("removed=0")
        print("count=%s" % len(data["facts"]))
        return 1
    data["facts"] = [item for item in data["facts"] if item["id"] != victim["id"]]
    _atomic_write(_path("memory.json"), data)
    print("removed=1")
    print("count=%s" % len(data["facts"]))
    return 0


def _query_tokens(text: str) -> list:
    tokens = re.findall(r"[a-z0-9_]{3,}", text.casefold())
    out = []
    for token in tokens:
        if token not in STOPWORDS and token not in out:
            out.append(token)
    return out[:12]


def cmd_memory_search(args) -> int:
    query = " ".join(args)
    tokens = _query_tokens(query)
    if not tokens:
        return 0
    scored = []
    for item in _load_memory()["facts"]:
        haystack = item["text"].casefold()
        score = sum(1 for token in tokens if token in haystack)
        if score:
            scored.append((score, item["id"], item))
    scored.sort(key=lambda row: (row[0], row[1]), reverse=True)
    for _, _, item in scored[:3]:
        print(_fact_line(item))
    return 0


# ---------------------------------------------------------------------------
# History commands
# ---------------------------------------------------------------------------

def cmd_history_add(args) -> int:
    if len(args) < 2:
        print("[storage] error: history-add needs user and ai text", file=sys.stderr)
        return 2
    user, ai = str(args[0]), str(args[1])
    intent = _one_line(args[2]) if len(args) > 2 else "unknown"
    data = _load_history()
    data["entries"].append({"time": _now(), "user": user, "ai": ai, "intent": intent or "unknown"})
    config = _load_config()
    limit = int(config.get("history_limit", 0) or 0)
    if limit and len(data["entries"]) > limit:
        data["entries"] = data["entries"][-limit:]
    _atomic_write(_path("history.json"), data)
    print("count=%s" % len(data["entries"]))
    return 0


def cmd_history_list(args) -> int:
    try:
        count = int(args[0]) if args else 10
    except (ValueError, IndexError):
        count = 10
    entries = _load_history()["entries"]
    if count > 0:
        entries = entries[-count:]
    for entry in entries:
        user = _one_line(entry.get("user", ""))
        ai = _one_line(entry.get("ai", ""))
        print("%s\t%s\t%s\t%s" % (_one_line(entry.get("time", "")), entry.get("intent", ""), user, ai))
    return 0


def cmd_history_count(args) -> int:
    print(len(_load_history()["entries"]))
    return 0


# ---------------------------------------------------------------------------
# Profile and status commands
# ---------------------------------------------------------------------------

PROFILE_FIELDS = ("name", "title", "rank", "xp", "messages", "stress", "study", "goal",
                  "created", "updated", "last_seen")


def _print_profile(profile: dict) -> None:
    for key in PROFILE_FIELDS:
        print("%s=%s" % (key, _one_line(profile.get(key, ""))))


def cmd_profile_get(args) -> int:
    profile = _load_profile()
    if args:
        key = args[0].strip()
        if key not in PROFILE_FIELDS:
            print("[storage] error: unknown profile field %s" % key, file=sys.stderr)
            return 2
        print(_one_line(profile.get(key, "")))
    else:
        _print_profile(profile)
    return 0


def cmd_profile_bump(args) -> int:
    try:
        xp_gain = max(0, int(args[0])) if args else 0
        stress_gain = max(0, int(args[1])) if len(args) > 1 else 0
    except (TypeError, ValueError):
        print("[storage] error: profile-bump needs integers", file=sys.stderr)
        return 2
    profile = _load_profile()
    old_rank = profile["rank"]
    profile["xp"] = max(0, int(profile.get("xp", 0)) + xp_gain)
    profile["messages"] = max(0, int(profile.get("messages", 0)) + 1)
    profile["stress"] = max(0, int(profile.get("stress", 0)) + stress_gain)
    ranks = _ranks()
    profile["rank"] = _rank_for_xp(profile["xp"], ranks)
    profile["updated"] = profile["last_seen"] = _now()
    _atomic_write(_path("profile.json"), profile)
    info = _rank_info(profile["xp"], ranks)
    promoted = 1 if profile["rank"] != old_rank else 0
    print("rank=%s" % profile["rank"])
    print("old_rank=%s" % old_rank)
    print("promoted=%s" % promoted)
    print("xp=%s" % profile["xp"])
    print("next_rank=%s" % info["next_rank"])
    print("next_xp=%s" % info["next_xp"])
    return 0


def cmd_profile_set(args) -> int:
    if len(args) < 2:
        print("[storage] error: profile-set needs field and value", file=sys.stderr)
        return 2
    key = args[0].strip()
    if key not in ("name", "title", "study", "goal"):
        print("[storage] error: profile-set only accepts name, title, study or goal", file=sys.stderr)
        return 2
    profile = _load_profile()
    profile[key] = _one_line(args[1]) or profile.get(key, "")
    profile["updated"] = profile["last_seen"] = _now()
    _atomic_write(_path("profile.json"), profile)
    _print_profile(profile)
    return 0


def cmd_rank_info(args) -> int:
    try:
        xp = max(0, int(args[0])) if args else 0
    except (TypeError, ValueError):
        xp = 0
    info = _rank_info(xp, _ranks())
    for key in ("rank", "next_rank", "next_xp", "remaining", "progress", "index", "total", "at_max"):
        print("%s=%s" % (key, info[key]))
    return 0


def cmd_status(args) -> int:
    profile = _load_profile()
    info = _rank_info(int(profile.get("xp", 0)), _ranks())
    _print_profile(profile)
    for key in ("next_rank", "next_xp", "remaining", "progress", "at_max"):
        print("%s=%s" % (key, info[key]))
    print("memory=%s" % len(_load_memory()["facts"]))
    print("history=%s" % len(_load_history()["entries"]))
    return 0


def cmd_config_get(args) -> int:
    config = _load_config()
    if args:
        key = args[0].strip()
        if key not in config:
            print("[storage] error: unknown config key %s" % key, file=sys.stderr)
            return 2
        value = config[key]
        print("1" if value is True else "0" if value is False else _one_line(value))
    else:
        for key in sorted(config):
            value = config[key]
            print("%s=%s" % (key, "1" if value is True else "0" if value is False else _one_line(value)))
    return 0


def cmd_config_set(args) -> int:
    if len(args) < 2:
        print("[storage] error: config-set needs key and value", file=sys.stderr)
        return 2
    key, raw = args[0].strip(), args[1]
    if key not in DEFAULT_CONFIG:
        print("[storage] error: unknown config key %s" % key, file=sys.stderr)
        return 2
    config = _load_config()
    if key in ("history_limit", "memory_limit", "llm_timeout"):
        try:
            config[key] = max(0, int(raw))
        except ValueError:
            print("[storage] error: %s must be an integer" % key, file=sys.stderr)
            return 2
    elif key == "llm_enabled":
        config[key] = str(raw).lower() in ("1", "true", "yes", "on")
    else:
        config[key] = _one_line(raw)
    _atomic_write(_path("config.json"), config)
    print("%s=%s" % (key, config[key]))
    return 0


def cmd_json_escape(args) -> int:
    import json as _json
    text = args[0] if args else sys.stdin.read()
    print(_json.dumps(text, ensure_ascii=False))
    return 0


def cmd_llm_parse(args) -> int:
    try:
        data = json.load(sys.stdin)
    except Exception as exc:
        print("[storage] error: invalid LLM JSON (%s)" % type(exc).__name__, file=sys.stderr)
        return 1
    candidates = []
    if isinstance(data, dict):
        choices = data.get("choices")
        if isinstance(choices, list) and choices:
            first = choices[0]
            if isinstance(first, dict):
                message = first.get("message")
                if isinstance(message, dict):
                    candidates.append(message.get("content"))
                candidates.append(first.get("text"))
        candidates.extend([data.get("response"), data.get("content")])
        message = data.get("message")
        if isinstance(message, dict):
            candidates.append(message.get("content"))
    for value in candidates:
        if isinstance(value, str) and value.strip():
            print(value.strip())
            return 0
    print("[storage] error: no assistant text in LLM response", file=sys.stderr)
    return 1


def cmd_memory_reset(args) -> int:
    data = _load_memory()
    removed = len(data["facts"])
    _atomic_write(_path("memory.json"), _default_memory())
    print("removed=%s count=0" % removed)
    return 0


def cmd_history_reset(args) -> int:
    data = _load_history()
    removed = len(data["entries"])
    _atomic_write(_path("history.json"), _default_history())
    print("removed=%s count=0" % removed)
    return 0


def cmd_profile_reset(args) -> int:
    old = _load_profile()
    data = _default_profile()
    for key in ("name", "title", "study", "goal"):
        if str(old.get(key, "")).strip():
            data[key] = old[key]
    data["rank"] = _rank_for_xp(0, _ranks())
    _atomic_write(_path("profile.json"), data)
    _print_profile(data)
    return 0


def cmd_reset(args) -> int:
    cmd_memory_reset([])
    cmd_history_reset([])
    cmd_profile_reset([])
    return 0


COMMANDS = {
    "init": cmd_init,
    "profile-get": cmd_profile_get,
    "profile-bump": cmd_profile_bump,
    "profile-set": cmd_profile_set,
    "memory-add": cmd_memory_add,
    "memory-list": cmd_memory_list,
    "memory-count": cmd_memory_count,
    "memory-forget": cmd_memory_forget,
    "memory-reset": cmd_memory_reset,
    "history-reset": cmd_history_reset,
    "profile-reset": cmd_profile_reset,
    "reset": cmd_reset,
    "memory-search": cmd_memory_search,
    "history-add": cmd_history_add,
    "history-list": cmd_history_list,
    "history-count": cmd_history_count,
    "rank-info": cmd_rank_info,
    "status": cmd_status,
    "config-get": cmd_config_get,
    "config-set": cmd_config_set,
    "json-escape": cmd_json_escape,
    "llm-parse": cmd_llm_parse,
}


def main(argv=None) -> int:
    argv = sys.argv if argv is None else argv
    try:
        sys.stdout.reconfigure(encoding="utf-8")
        sys.stderr.reconfigure(encoding="utf-8")
    except Exception:
        pass
    if len(argv) < 2 or argv[1] in ("-h", "--help"):
        print("usage: storage.py <%s>" % "|".join(sorted(COMMANDS)))
        return 0 if len(argv) >= 2 else 2
    command = COMMANDS.get(argv[1])
    if command is None:
        print("[storage] error: unknown command %s" % argv[1], file=sys.stderr)
        return 2
    try:
        return int(command(argv[2:]) or 0)
    except BrokenPipeError:
        return 0
    except Exception as exc:
        print("[storage] error: %s: %s" % (type(exc).__name__, exc), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())


