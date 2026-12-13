#!/usr/bin/env bash
# Generic helpers: safe config loading, text utilities and storage plumbing.

# ---------------------------------------------------------------------------
# Text helpers
# ---------------------------------------------------------------------------

trim() {
    local value="${1-}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "$value"
}

to_lower() {
    printf '%s' "${1-}" | tr '[:upper:]' '[:lower:]'
}

squash_whitespace() {
    local value="${1-}"
    value="${value//$'\r'/ }"
    value="${value//$'\n'/ }"
    value="${value//$'\t'/ }"
    while [[ "$value" == *"  "* ]]; do value="${value//  / }"; done
    trim "$value"
}

has_phrase() {
    local haystack="${1-}"
    shift || true
    local phrase
    for phrase in "$@"; do
        [[ "$haystack" == *"$phrase"* ]] && return 0
    done
    return 1
}

has_word() {
    local haystack="${1-}"
    shift || true
    local word
    for word in "$@"; do
        # Keywords are plain words/phrases; this gives real word boundaries
        # instead of matching "hi" inside "this".
        [[ "$haystack" =~ (^|[^[:alnum:]_])${word}([^[:alnum:]_]|$) ]] && return 0
    done
    return 1
}

starts_with() {
    [[ "${1-}" == "$2"* ]]
}

is_integer() {
    [[ "${1-}" =~ ^[0-9]+$ ]]
}

repeat_char() {
    local char="${1-}" count="${2:-0}" out=""
    while (( count-- > 0 )); do out+="$char"; done
    printf '%s' "$out"
}

pick_from() {
    local -n _pick_array="$1"
    local count="${#_pick_array[@]}"
    if (( count == 0 )); then REPLY=""; return 1; fi
    REPLY="${_pick_array[RANDOM % count]}"
}

# Format placeholders without eval.
format_reply() {
    local text="${1-}"
    text="${text//\{name\}/$PROFILE_NAME}"
    text="${text//\{rank\}/$PROFILE_RANK}"
    text="${text//\{xp\}/$PROFILE_XP}"
    text="${text//\{title\}/$PROFILE_TITLE}"
    text="${text//\{assistant\}/$ASSISTANT_NAME}"
    printf '%s' "$text"
}

# ---------------------------------------------------------------------------
# Safe config loader (never sources the file)
# ---------------------------------------------------------------------------

load_settings() {
    local file="$1" line key value
    [ -f "$file" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        line="$(trim "$line")"
        case "$line" in
            ''|'#'*) continue ;;
        esac
        [[ "$line" =~ ^([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]] || continue
        key="${BASH_REMATCH[1]}"
        value="$(trim "${BASH_REMATCH[2]}")"
        if [[ "$value" == \"* ]] && [[ "$value" == *\" ]]; then
            value="${value:1:${#value}-2}"
        elif [[ "$value" == \'* ]] && [[ "$value" == *\' ]]; then
            value="${value:1:${#value}-2}"
        fi
        case "$key" in
            ASSISTANT_NAME|USER_LABEL|CLEAR_ON_START|COLOR_MODE|TYPEWRITER|\
            TYPEWRITER_DELAY|HISTORY_DISPLAY_LIMIT|MAX_INPUT_LENGTH|\
            ALLOW_ELIZA_MODE|LLM_ENABLED|LLM_ENDPOINT|LLM_MODEL|\
            LLM_API_KEY_ENV|LLM_TIMEOUT)
                printf -v "$key" '%s' "$value"
                ;;
        esac
    done < "$file"
}

# ---------------------------------------------------------------------------
# Storage backend detection and plumbing
# ---------------------------------------------------------------------------

declare -a STORAGE_ARGV=()
STORAGE_BACKEND=""
STORAGE_OK=0

_python_usable() {
    local candidate="$1"
    shift
    command -v "$candidate" >/dev/null 2>&1 || return 1
    "$candidate" "$@" -c 'import json, sys' >/dev/null 2>&1
}

storage_detect_backend() {
    STORAGE_ARGV=()
    STORAGE_BACKEND=""
    local requested="${KRNL_STORAGE_BACKEND:-auto}"
    local py_helper="$APP_DIR/lib/storage.py"
    local pl_helper="$APP_DIR/lib/storage.pl"

    if [ "$requested" = "python" ] || [ "$requested" = "auto" ]; then
        if _python_usable python3; then
            STORAGE_BACKEND="python"
            STORAGE_ARGV=(python3 "$py_helper")
        elif _python_usable python; then
            STORAGE_BACKEND="python"
            STORAGE_ARGV=(python "$py_helper")
        elif command -v py >/dev/null 2>&1 && py -3 -c 'import json' >/dev/null 2>&1; then
            STORAGE_BACKEND="python"
            STORAGE_ARGV=(py -3 "$py_helper")
        fi
        if [ "$STORAGE_BACKEND" = "python" ] && command -v cygpath >/dev/null 2>&1; then
            STORAGE_ARGV[${#STORAGE_ARGV[@]}-1]="$(cygpath -w "$py_helper")"
        fi
    fi

    if [ -z "$STORAGE_BACKEND" ] && { [ "$requested" = "perl" ] || [ "$requested" = "auto" ]; }; then
        if command -v perl >/dev/null 2>&1 && perl -MJSON::PP -e '1' >/dev/null 2>&1; then
            STORAGE_BACKEND="perl"
            STORAGE_ARGV=(perl "$pl_helper")
        fi
    fi

    [ -n "$STORAGE_BACKEND" ]
}

storage_label() {
    case "$STORAGE_BACKEND" in
        python) printf 'Python 3 stdlib' ;;
        perl)   printf 'Perl JSON::PP' ;;
        *)      printf 'unavailable' ;;
    esac
}

storage_run() {
    [ "${STORAGE_OK:-0}" = 1 ] || return 1
    local storage_dir="${KRNL_STORAGE_DIR:-$APP_DIR/storage}"
    if [ "$STORAGE_BACKEND" = "python" ]; then
        local root="$APP_DIR" sdir="$storage_dir"
        if command -v cygpath >/dev/null 2>&1; then
            root="$(cygpath -w "$root")"
            sdir="$(cygpath -w "$sdir")"
        fi
        KRNL_ROOT="$root" KRNL_STORAGE_DIR="$sdir" PYTHONIOENCODING=utf-8 \
            "${STORAGE_ARGV[@]}" "$@"
    else
        if command -v cygpath >/dev/null 2>&1 && [[ "$storage_dir" =~ ^[A-Za-z]:[\\/] ]]; then
            storage_dir="$(cygpath -u "$storage_dir")"
        fi
        KRNL_ROOT="$APP_DIR" KRNL_STORAGE_DIR="$storage_dir" \
            "${STORAGE_ARGV[@]}" "$@"
    fi
}

# ---------------------------------------------------------------------------
# Misc
# ---------------------------------------------------------------------------

file_mtime() {
    [ -e "$1" ] || { printf 'unknown'; return; }
    date -r "$1" '+%Y-%m-%d %H:%M' 2>/dev/null || printf 'unknown'
}

print_kv() {
    # Prints shell-friendly key=value pairs from a storage result.
    local line
    while IFS= read -r line || [ -n "$line" ]; do
        [ -n "$line" ] && printf '%s\n' "$line"
    done
}
