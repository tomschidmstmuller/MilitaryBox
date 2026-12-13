#!/usr/bin/env bash
# KRNL AI functional tests. Runs entirely in Git Bash; no Python required.
# Usage: bash tests/run_tests.sh

set -u
set -o pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
cd "$ROOT" || exit 1

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

PASS=0
FAIL=0
CURRENT=""

section() {
    printf '\n== %s ==\n' "$1"
}

start() {
    CURRENT="$1"
}

ok() {
    PASS=$((PASS + 1))
    printf '  PASS  %s\n' "$CURRENT"
}

bad() {
    FAIL=$((FAIL + 1))
    printf '  FAIL  %s\n' "$CURRENT"
    [ -n "${1-}" ] && printf '        %s\n' "$1"
}

assert_eq() {
    local expected="$1" actual="$2"
    if [ "$expected" = "$actual" ]; then
        ok
    else
        bad "expected [$expected], got [$actual]"
    fi
}

assert_contains() {
    local haystack="$1" needle="$2"
    if [[ "$haystack" == *"$needle"* ]]; then
        ok
    else
        bad "missing [$needle]; output: $(printf '%s' "$haystack" | head -c 300)"
    fi
}

assert_not_contains() {
    local haystack="$1" needle="$2"
    if [[ "$haystack" != *"$needle"* ]]; then
        ok
    else
        bad "unexpected [$needle]"
    fi
}

assert_file() {
    if [ -f "$1" ]; then ok; else bad "missing file $1"; fi
}

# ---------------------------------------------------------------------------
section "storage backend"
# ---------------------------------------------------------------------------
export KRNL_STORAGE_BACKEND=perl
STORE="$TMP_ROOT/store"
export KRNL_STORAGE_DIR="$STORE"

start "init creates JSON files"
out="$(perl lib/storage.pl init 2>&1)"
assert_eq "0" "$?"
for f in profile.json memory.json history.json ranks.json config.json; do
    assert_file "$STORE/$f"
done

start "profile defaults are valid"
out="$(perl lib/storage.pl profile-get)"
assert_contains "$out" "name=Commander"
assert_contains "$out" "xp=0"
assert_contains "$out" "rank=Recruit"

start "profile bump awards XP and rank"
out="$(perl lib/storage.pl profile-bump 100 1)"
assert_contains "$out" "rank=Private"
assert_contains "$out" "promoted=1"
assert_contains "$out" "xp=100"

start "rank info advances thresholds"
out="$(perl lib/storage.pl rank-info 1000)"
assert_contains "$out" "rank=Lieutenant"
assert_contains "$out" "next_rank=Captain"

# ---------------------------------------------------------------------------
section "memory"
# ---------------------------------------------------------------------------
start "memory add"
out="$(perl lib/storage.pl memory-add "my favourite colour is blue" command)"
assert_contains "$out" "id=1"
assert_contains "$out" "duplicate=0"

start "memory duplicate detection"
out="$(perl lib/storage.pl memory-add "my favourite colour is blue" command)"
assert_contains "$out" "id=1"
assert_contains "$out" "duplicate=1"

start "memory list"
out="$(perl lib/storage.pl memory-list)"
assert_contains "$out" "my favourite colour is blue"

start "memory search"
out="$(perl lib/storage.pl memory-search "what is my favourite colour")"
assert_contains "$out" "my favourite colour is blue"

start "unicode survives the round trip"
perl lib/storage.pl memory-add "café ☕ and a \"quote\"" chat >/dev/null
out="$(perl lib/storage.pl memory-list)"
assert_contains "$out" "café ☕ and a \"quote\""

start "memory forget by id"
out="$(perl lib/storage.pl memory-forget 1)"
assert_contains "$out" "removed=1"
assert_contains "$out" "count=1"

start "memory forget last"
out="$(perl lib/storage.pl memory-forget last)"
assert_contains "$out" "removed=1"
assert_contains "$out" "count=0"

# ---------------------------------------------------------------------------
section "history"
# ---------------------------------------------------------------------------
start "history add and list"
perl lib/storage.pl history-add "hello" "hi there" greeting >/dev/null
out="$(perl lib/storage.pl history-list 5)"
assert_contains "$out" "hello"
assert_contains "$out" "hi there"
assert_contains "$out" "greeting"

start "history count"
out="$(perl lib/storage.pl history-count)"
assert_eq "1" "$out"

# ---------------------------------------------------------------------------
section "config"
# ---------------------------------------------------------------------------
start "config set and get"
perl lib/storage.pl config-set memory_limit 5 >/dev/null
out="$(perl lib/storage.pl config-get memory_limit)"
assert_eq "5" "$out"

start "config rejects bad keys"
perl lib/storage.pl config-set not_a_key 1 >/dev/null 2>&1
assert_eq "2" "$?"

# ---------------------------------------------------------------------------
section "recovery"
# ---------------------------------------------------------------------------
start "corrupt JSON is backed up and replaced"
printf '{ this is not json' > "$STORE/memory.json"
out="$(perl lib/storage.pl memory-count 2>/dev/null)"
assert_eq "0" "$out"
backup_count=$(find "$STORE" -name 'memory.json.corrupt-*' | wc -l | tr -d ' ')
if [ "$backup_count" -ge 1 ]; then ok; else bad "no backup created"; fi

start "missing file is recreated"
rm -f "$STORE/profile.json"
out="$(perl lib/storage.pl profile-get)"
assert_contains "$out" "name=Commander"
assert_file "$STORE/profile.json"

start "reset clears progress but keeps the name"
perl lib/storage.pl profile-set name Tester >/dev/null
perl lib/storage.pl profile-bump 500 0 >/dev/null
perl lib/storage.pl memory-add "temporary fact" command >/dev/null
perl lib/storage.pl history-add "x" "y" test >/dev/null
perl lib/storage.pl reset >/dev/null
profile="$(perl lib/storage.pl profile-get)"
assert_contains "$profile" "name=Tester"
assert_contains "$profile" "xp=0"
assert_eq "0" "$(perl lib/storage.pl memory-count)"
assert_eq "0" "$(perl lib/storage.pl history-count)"

# ---------------------------------------------------------------------------
section "application: conversation"
# ---------------------------------------------------------------------------
APP_STORE="$TMP_ROOT/app"
export KRNL_STORAGE_DIR="$APP_STORE"

start "piped conversation works end to end"
out="$(printf 'hello\nremember that my favourite language is bash\nwhat is my favourite language\nwhat is 6*7\n/status\n/history 2\n/name Tester\n/exit\n' \
    | KRNL_QUIET=1 bash main.sh 2>&1)"
status=$?
assert_eq "0" "$status"
assert_contains "$out" "KRNL >"
assert_contains "$out" "Stored as memory #1"
assert_contains "$out" "my favourite language is bash"
assert_contains "$out" "6 * 7 = 42"
assert_contains "$out" "Callsign : Commander"
assert_contains "$out" "Callsign saved: Tester"
assert_contains "$out" "CONVERSATION HISTORY"

start "state persists across runs"
out="$(printf '/status\n/exit\n' | KRNL_QUIET=1 bash main.sh 2>&1)"
assert_contains "$out" "Callsign : Tester"
assert_contains "$out" "Memory   : 1 fact(s)"

start "ELIZA mode reflects and exits"
out="$(printf '/eliza\nI am worried\ngoodbye\n/exit\n' | KRNL_QUIET=1 bash main.sh 2>&1)"
assert_contains "$out" "ELIZA mode enabled"
assert_contains "$out" "How long have you been worried?"
assert_contains "$out" "Returning to standard KRNL mode"

start "commands: help and unknown"
out="$(printf '/help\n/nope\n/exit\n' | KRNL_QUIET=1 bash main.sh 2>&1)"
assert_contains "$out" "COMMAND REFERENCE"
assert_contains "$out" "Unknown command: /nope"

start "reset requires confirmation"
out="$(printf '/remember temp fact\n/reset\nno\n/memory\n/exit\n' | KRNL_QUIET=1 bash main.sh 2>&1)"
assert_contains "$out" "Reset cancelled"
assert_contains "$out" "temp fact"

start "reset with confirmation clears data"
out="$(printf '/reset confirm\n/memory\n/exit\n' | KRNL_QUIET=1 bash main.sh 2>&1)"
assert_contains "$out" "Reset complete"
assert_contains "$out" "Memory banks are empty"

start "empty input is ignored without crashing"
out="$(printf '\n\n   \nhello\n/exit\n' | KRNL_QUIET=1 bash main.sh 2>&1)"
assert_eq "0" "$?"
assert_contains "$out" "KRNL >"

start "over-long input is rejected"
long_input="$(head -c 2100 /dev/zero | tr '\0' 'a')"
out="$(printf '%s\n/exit\n' "$long_input" | KRNL_QUIET=1 bash main.sh 2>&1)"
assert_contains "$out" "Input is too long"

start "corrupt storage does not crash the app"
printf '{bad json' > "$APP_STORE/memory.json"
out="$(printf '/memory\n/exit\n' | KRNL_QUIET=1 bash main.sh 2>&1)"
assert_eq "0" "$?"
assert_contains "$out" "Memory banks are empty"

start "app runs from another working directory"
out="$(cd "$TMP_ROOT" && printf '/exit\n' | KRNL_QUIET=1 bash "$ROOT/main.sh" 2>&1)"
assert_eq "0" "$?"
assert_contains "$out" "KRNL >"

# ---------------------------------------------------------------------------
section "files"
# ---------------------------------------------------------------------------
start "configuration and docs exist"
assert_file "$ROOT/config/settings.conf"
assert_file "$ROOT/README.md"
assert_file "$ROOT/source/merged.py"

start "--version exits cleanly"
out="$(bash main.sh --version)"
assert_contains "$out" "KRNL AI Terminal"

# ---------------------------------------------------------------------------
printf '\n----------------------------------------\n'
printf 'TOTAL: %s passed, %s failed\n' "$PASS" "$FAIL"
if [ "$FAIL" -gt 0 ]; then
    exit 1
fi
exit 0
