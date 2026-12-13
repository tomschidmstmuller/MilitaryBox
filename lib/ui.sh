#!/usr/bin/env bash
# ANSI terminal UI. All colour handling lives here.

C_RESET=""
C_BOLD=""
C_DIM=""
C_RED=""
C_GREEN=""
C_YELLOW=""
C_BLUE=""
C_CYAN=""
C_MAGENTA=""
C_WHITE=""

ui_init() {
    local mode="${COLOR_MODE:-auto}"
    local use_color=0
    [ "${KRNL_NO_COLOR:-0}" = "1" ] && mode="never"
    if [ "$mode" = "always" ] || [ "${KRNL_FORCE_COLOR:-0}" = "1" ]; then
        use_color=1
    elif [ "$mode" = "never" ]; then
        use_color=0
    elif [ -t 1 ]; then
        use_color=1
    fi
    if [ "$use_color" = "1" ]; then
        C_RESET=$'\033[0m'
        C_BOLD=$'\033[1m'
        C_DIM=$'\033[2m'
        C_RED=$'\033[31m'
        C_GREEN=$'\033[32m'
        C_YELLOW=$'\033[33m'
        C_BLUE=$'\033[34m'
        C_CYAN=$'\033[36m'
        C_MAGENTA=$'\033[35m'
        C_WHITE=$'\033[97m'
    fi
}

ui_clear() {
    [ "${KRNL_NO_CLEAR:-0}" = "1" ] && return 0
    printf '\033[2J\033[H'
}

ui_rule() {
    printf '%s%s%s\n' "$C_DIM" "$(repeat_char '─' 40)" "$C_RESET"
}

ui_banner() {
    printf '%s%s╔══════════════════════════════════════╗%s\n' "$C_CYAN" "$C_BOLD" "$C_RESET"
    printf '%s║           KRNL AI TERMINAL           ║%s\n' "$C_BOLD" "$C_RESET"
    printf '%s║         Personal AI Assistant        ║%s\n' "$C_DIM" "$C_RESET"
    printf '%s%s╚══════════════════════════════════════╝%s\n' "$C_CYAN" "$C_BOLD" "$C_RESET"
}

ui_small_banner() {
    printf '%s%sKRNL AI TERMINAL%s %s· offline rule engine%s\n' \
        "$C_BOLD" "$C_CYAN" "$C_RESET" "$C_DIM" "$C_RESET"
}

ui_system() {
    local text="${1-}"
    local line first=1
    while IFS= read -r line || [ -n "$line" ]; do
        if (( first )); then
            printf '%s[KRNL]%s %s\n' "$C_CYAN" "$C_RESET" "$line"
            first=0
        elif [ -n "$line" ]; then
            printf '       %s\n' "$line"
        else
            printf '\n'
        fi
    done <<< "$text"
}

ui_info() {
    local text="${1-}"
    printf '%s%s%s\n' "$C_DIM" "$text" "$C_RESET"
}

ui_success() {
    printf '%s%s%s\n' "$C_GREEN" "${1-}" "$C_RESET"
}

ui_warn() {
    printf '%s%s%s\n' "$C_YELLOW" "${1-}" "$C_RESET"
}

ui_error() {
    printf '%s%s%s\n' "$C_RED" "${1-}" "$C_RESET"
}

ui_muted_status() {
    printf '%s%s%s\n' "$C_DIM" "${1-}" "$C_RESET"
}

ui_assistant() {
    local text="${1-}" line first=1
    while IFS= read -r line || [ -n "$line" ]; do
        if (( first )); then
            printf '%s%s%s%s >%s %s\n' "$C_BOLD" "$C_MAGENTA" "${ASSISTANT_NAME:-KRNL}" "$C_RESET" "$C_RESET" "$line"
            first=0
        elif [ -n "$line" ]; then
            printf '       %s\n' "$line"
        else
            printf '\n'
        fi
    done <<< "$text"
}

ui_user_prompt() {
    printf '%s%s%s%s >%s ' "$C_BOLD" "$C_GREEN" "${USER_LABEL:-USER}" "$C_RESET" "$C_RESET"
}

ui_section() {
    printf '\n%s%s%s\n' "$C_DIM" "${1-}" "$C_RESET"
}

ui_type_line() {
    local text="${1-}"
    if [ "${TYPEWRITER:-0}" = "1" ]; then
        local i
        for (( i = 0; i < ${#text}; i++ )); do
            printf '%s' "${text:i:1}"
            sleep "${TYPEWRITER_DELAY:-0.004}" 2>/dev/null || true
        done
        printf '\n'
    else
        printf '%s\n' "$text"
    fi
}

ui_boot() {
    local facts="${1:-0}"
    printf '\n'
    ui_banner
    printf '\n'
    ui_system "System initialized."
    ui_system "Memory loaded: ${facts} fact(s)."
    ui_system "Profile loaded: ${PROFILE_NAME} | ${PROFILE_RANK} | ${PROFILE_XP} XP."
    ui_system "Ready. Type /help for commands."
    printf '\n'
}

ui_shutdown() {
    printf '\n'
    ui_rule
    ui_info "Session closed. Memory and history are saved."
    ui_info "Run 'bash main.sh' to return."
}
