#!/usr/bin/env bash
# KRNL AI Terminal — Bash-native entry point.
# Legacy lineage: PookieGPT + KRNL System + ELIZA (see source/).

set -u
set -o pipefail

# ---------------------------------------------------------------------------
# Locate the application, regardless of the current working directory.
# ---------------------------------------------------------------------------
APP_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
export APP_DIR
cd "$APP_DIR" || {
    printf 'KRNL: cannot enter application directory: %s\n' "$APP_DIR" >&2
    exit 1
}

# ---------------------------------------------------------------------------
# Defaults (overridden by config/settings.conf)
# ---------------------------------------------------------------------------
ASSISTANT_NAME="KRNL"
USER_LABEL="USER"
CLEAR_ON_START=1
COLOR_MODE="auto"
TYPEWRITER=0
TYPEWRITER_DELAY="0.004"
HISTORY_DISPLAY_LIMIT=10
MAX_INPUT_LENGTH=2000
ALLOW_ELIZA_MODE=1
LLM_ENABLED=0
LLM_ENDPOINT=""
LLM_MODEL=""
LLM_API_KEY_ENV="KRNL_LLM_API_KEY"
LLM_TIMEOUT=20

KRNL_STORAGE_DIR="${KRNL_STORAGE_DIR:-$APP_DIR/storage}"
export KRNL_STORAGE_DIR

KRNL_QUIET="${KRNL_QUIET:-0}"
KRNL_DEBUG="${KRNL_DEBUG:-0}"
KRNL_NO_CLEAR="${KRNL_NO_CLEAR:-0}"
SHOW_BANNER=1

usage() {
    cat <<'EOF'
KRNL AI Terminal

Usage:
  bash main.sh [options]

Options:
  --no-banner     Skip the startup banner
  --no-clear      Do not clear the screen at startup
  --no-color      Disable ANSI colours
  --storage DIR   Use an alternate storage directory
  --version       Print version and exit
  --help          Show this help and exit

Environment:
  KRNL_STORAGE_DIR      Override storage directory
  KRNL_STORAGE_BACKEND  auto | python | perl
  KRNL_QUIET=1          Minimal output (used by tests)
  KRNL_DEBUG=1          Print intent/state diagnostics
EOF
}

while (( $# > 0 )); do
    case "$1" in
        --no-banner) SHOW_BANNER=0 ;;
        --no-clear)  KRNL_NO_CLEAR=1 ;;
        --no-color)  KRNL_NO_COLOR=1 ;;
        --version)
            printf 'KRNL AI Terminal 1.0 (Bash)\n'
            exit 0
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        --storage)
            shift
            if [ -z "${1-}" ]; then
                printf 'KRNL: --storage needs a directory\n' >&2
                exit 2
            fi
            KRNL_STORAGE_DIR="$1"
            export KRNL_STORAGE_DIR
            ;;
        *)
            printf 'KRNL: unknown option: %s (try --help)\n' "$1" >&2
            exit 2
            ;;
    esac
    shift
done

# ---------------------------------------------------------------------------
# Load configuration and libraries
# ---------------------------------------------------------------------------
for required in lib/utils.sh lib/ui.sh lib/storage.pl lib/storage.py \
                engine/memory.sh engine/context.sh modules/pookiegpt.sh \
                modules/krnl.sh modules/eliza.sh engine/response.sh \
                engine/commands.sh; do
    if [ ! -f "$APP_DIR/$required" ]; then
        printf 'KRNL: missing required file: %s\n' "$required" >&2
        exit 1
    fi
done

# shellcheck source=/dev/null
. "$APP_DIR/lib/utils.sh"
load_settings "$APP_DIR/config/settings.conf"
# shellcheck source=/dev/null
. "$APP_DIR/lib/ui.sh"
# shellcheck source=/dev/null
. "$APP_DIR/engine/memory.sh"
# shellcheck source=/dev/null
. "$APP_DIR/engine/context.sh"
# shellcheck source=/dev/null
. "$APP_DIR/modules/pookiegpt.sh"
# shellcheck source=/dev/null
. "$APP_DIR/modules/krnl.sh"
# shellcheck source=/dev/null
. "$APP_DIR/modules/eliza.sh"
# shellcheck source=/dev/null
. "$APP_DIR/engine/response.sh"
# shellcheck source=/dev/null
. "$APP_DIR/engine/commands.sh"

ui_init
CHAT_MODE="standard"
INTERRUPTED=0
trap 'INTERRUPTED=1; printf "\n"' INT

# ---------------------------------------------------------------------------
# Startup
# ---------------------------------------------------------------------------
if ! storage_init; then
    ui_warn "[KRNL] Running without persistent storage this session."
    ui_info "       Conversation works, but XP, memory and history will not be saved."
fi

PROFILE_NAME="${PROFILE_NAME:-Commander}"
PROFILE_RANK="${PROFILE_RANK:-Recruit}"
PROFILE_XP="${PROFILE_XP:-0}"
MEMORY_COUNT="$(memory_count 2>/dev/null || printf '0')"
is_integer "$MEMORY_COUNT" || MEMORY_COUNT=0

if [ "$SHOW_BANNER" = "1" ] && [ "$KRNL_QUIET" != "1" ]; then
    if [ "${CLEAR_ON_START:-0}" = "1" ] && [ "$KRNL_NO_CLEAR" != "1" ] && [ -t 1 ]; then
        ui_clear
    fi
    ui_boot "$MEMORY_COUNT"
fi

# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------
while :; do
    if [ -t 0 ]; then
        ui_user_prompt
    fi

    if ! IFS= read -r raw_input; then
        if [ "$INTERRUPTED" = "1" ]; then
            INTERRUPTED=0
            [ -t 0 ] && printf '\n'
            continue
        fi
        # EOF (Ctrl+D or piped input ended)
        printf '\n'
        pick_from KRNL_GOODBYE
        ui_assistant "$REPLY"
        break
    fi
    INTERRUPTED=0

    # Normalise: strip CR, tabs and repeated whitespace at the edges.
    input="${raw_input%$'\r'}"
    input="$(trim "$input")"

    if [ -z "$input" ]; then
        continue
    fi

    if [ "${#input}" -gt "${MAX_INPUT_LENGTH:-2000}" ]; then
        ui_warn "[KRNL] Input is too long (${#input} characters, limit ${MAX_INPUT_LENGTH})."
        continue
    fi

    if [[ "$input" == /* ]]; then
        command_dispatch "$input"
        if [ "$COMMAND_EXIT" = "1" ]; then
            break
        fi
        continue
    fi

    if [ "$KRNL_DEBUG" = "1" ]; then
        ui_info "[debug] mode=${CHAT_MODE} turns=${CTX_TURNS} prev=${CTX_PREV_INTENT:-none} topic=${CTX_TOPIC:-none}"
    fi

    response_generate "$input"
    ui_assistant "$REPLY"

    if [ "$CHAT_EXIT_REQUESTED" = "1" ]; then
        break
    fi

    if [ "$KRNL_DEBUG" = "1" ]; then
        ui_info "[debug] intent=${INTENT} xp_gain=${XP_AWARD} rank=${PROFILE_RANK} xp=${PROFILE_XP}"
    fi
done

# ---------------------------------------------------------------------------
# Shutdown
# ---------------------------------------------------------------------------
if [ "$STORAGE_OK" = "1" ]; then
    storage_run init >/dev/null 2>&1 || true
fi
if [ "$KRNL_QUIET" != "1" ]; then
    ui_shutdown
fi
exit 0
