#!/usr/bin/env bash
# Persistent profile, memory and history wrappers around the JSON helper.

PROFILE_NAME="Commander"
PROFILE_TITLE="Commander"
PROFILE_RANK="Recruit"
PROFILE_XP=0
PROFILE_MESSAGES=0
PROFILE_STRESS=0
PROFILE_STUDY=""
PROFILE_GOAL=""
PROFILE_PROMOTED=0
PROFILE_OLD_RANK="Recruit"

MEMORY_LAST_ID=0
MEMORY_COUNT=0
MEMORY_DUPLICATE=0

storage_init() {
    if ! storage_detect_backend; then
        STORAGE_OK=0
        ui_error "[KRNL] No JSON backend found."
        ui_info "Install Python 3, or make sure Perl with JSON::PP is on PATH."
        return 1
    fi
    STORAGE_OK=1
    if ! storage_run init >/dev/null 2>&1; then
        STORAGE_OK=0
        ui_error "[KRNL] Storage initialisation failed; running in memory-only mode."
        return 1
    fi
    profile_load
    return 0
}

profile_load() {
    local out line key value
    if ! out="$(storage_run profile-get 2>/dev/null)"; then
        return 1
    fi
    while IFS='=' read -r key value; do
        case "$key" in
            name) PROFILE_NAME="$value" ;;
            title) PROFILE_TITLE="$value" ;;
            rank) PROFILE_RANK="$value" ;;
            xp) PROFILE_XP="${value:-0}" ;;
            messages) PROFILE_MESSAGES="${value:-0}" ;;
            stress) PROFILE_STRESS="${value:-0}" ;;
            study) PROFILE_STUDY="$value" ;;
            goal) PROFILE_GOAL="$value" ;;
        esac
    done <<< "$out"
    # Keep values safe for display even if the JSON was hand-edited.
    PROFILE_NAME="$(squash_whitespace "${PROFILE_NAME:-Commander}")"
    PROFILE_TITLE="$(squash_whitespace "${PROFILE_TITLE:-Commander}")"
    PROFILE_RANK="$(squash_whitespace "${PROFILE_RANK:-Recruit}")"
    is_integer "$PROFILE_XP" || PROFILE_XP=0
    is_integer "$PROFILE_MESSAGES" || PROFILE_MESSAGES=0
    is_integer "$PROFILE_STRESS" || PROFILE_STRESS=0
    return 0
}

profile_bump() {
    local xp_gain="${1:-0}" stress_gain="${2:-0}"
    is_integer "$xp_gain" || xp_gain=0
    is_integer "$stress_gain" || stress_gain=0
    PROFILE_PROMOTED=0
    PROFILE_OLD_RANK="$PROFILE_RANK"
    [ "$STORAGE_OK" = "1" ] || {
        PROFILE_XP=$((PROFILE_XP + xp_gain))
        PROFILE_MESSAGES=$((PROFILE_MESSAGES + 1))
        PROFILE_STRESS=$((PROFILE_STRESS + stress_gain))
        return 0
    }
    local out line key value
    if ! out="$(storage_run profile-bump "$xp_gain" "$stress_gain" 2>/dev/null)"; then
        ui_warn "[KRNL] Could not save progress; continuing this session."
        return 1
    fi
    while IFS='=' read -r key value; do
        case "$key" in
            rank) PROFILE_RANK="$value" ;;
            old_rank) PROFILE_OLD_RANK="$value" ;;
            promoted) PROFILE_PROMOTED="${value:-0}" ;;
            xp) PROFILE_XP="${value:-0}" ;;
        esac
    done <<< "$out"
    PROFILE_MESSAGES=$((PROFILE_MESSAGES + 1))
    PROFILE_STRESS=$((PROFILE_STRESS + stress_gain))
    is_integer "$PROFILE_XP" || PROFILE_XP=0
    return 0
}

profile_rank_info() {
    RANK_CURRENT="$PROFILE_RANK"
    RANK_NEXT="$PROFILE_RANK"
    RANK_NEXT_XP=0
    RANK_REMAINING=0
    RANK_PROGRESS=100
    RANK_AT_MAX=1
    [ "$STORAGE_OK" = "1" ] || return 0
    local out line key value
    if ! out="$(storage_run rank-info "$PROFILE_XP" 2>/dev/null)"; then
        return 0
    fi
    while IFS='=' read -r key value; do
        case "$key" in
            rank) RANK_CURRENT="$value" ;;
            next_rank) RANK_NEXT="$value" ;;
            next_xp) RANK_NEXT_XP="${value:-0}" ;;
            remaining) RANK_REMAINING="${value:-0}" ;;
            progress) RANK_PROGRESS="${value:-0}" ;;
            at_max) RANK_AT_MAX="${value:-0}" ;;
        esac
    done <<< "$out"
    return 0
}

memory_count() {
    local out
    if out="$(storage_run memory-count 2>/dev/null)"; then
        is_integer "$out" && MEMORY_COUNT="$out"
    fi
    printf '%s' "$MEMORY_COUNT"
}

memory_add() {
    local text="$1" source="${2:-command}"
    MEMORY_DUPLICATE=0
    MEMORY_LAST_ID=0
    [ "$STORAGE_OK" = "1" ] || return 1
    local out line key value
    if ! out="$(storage_run memory-add "$text" "$source" 2>/dev/null)"; then
        return 1
    fi
    while IFS='=' read -r key value; do
        case "$key" in
            id) MEMORY_LAST_ID="${value:-0}" ;;
            count) MEMORY_COUNT="${value:-0}" ;;
            duplicate) MEMORY_DUPLICATE="${value:-0}" ;;
        esac
    done <<< "$out"
    return 0
}

memory_list() {
    [ "$STORAGE_OK" = "1" ] || return 1
    local out line id created text count=0
    if ! out="$(storage_run memory-list 2>/dev/null)"; then
        ui_error "[KRNL] Could not read memory."
        return 1
    fi
    if [ -z "$out" ]; then
        ui_info "[KRNL] Memory banks are empty. Use /remember <text> to add one."
        return 1
    fi
    ui_section "[ MEMORY BANKS ]"
    while IFS=$'\t' read -r id created text; do
        [ -z "$id" ] && continue
        printf '  %s#%-3s%s %s%s%s\n' "$C_YELLOW" "$id" "$C_RESET" "$C_DIM" "$created" "$C_RESET"
        printf '        %s\n' "$text"
        count=$((count + 1))
    done <<< "$out"
    ui_muted_status "  ${count} fact(s) stored."
    return 0
}

memory_search() {
    local query="$1"
    [ "$STORAGE_OK" = "1" ] || return 1
    storage_run memory-search "$query" 2>/dev/null
}

memory_forget() {
    local id="$1"
    [ "$STORAGE_OK" = "1" ] || return 1
    local out line key value removed=0 count=0
    if ! out="$(storage_run memory-forget "$id" 2>/dev/null)"; then
        return 1
    fi
    while IFS='=' read -r key value; do
        case "$key" in
            removed) removed="${value:-0}" ;;
            count) count="${value:-0}" ;;
        esac
    done <<< "$out"
    MEMORY_COUNT="$count"
    [ "$removed" = "1" ] && return 0
    return 1
}

history_add() {
    local user="$1" ai="$2" intent="${3:-unknown}"
    [ "$STORAGE_OK" = "1" ] || return 0
    storage_run history-add "$user" "$ai" "$intent" >/dev/null 2>&1 || \
        ui_warn "[KRNL] Could not write conversation history."
    return 0
}

history_count() {
    local out
    if out="$(storage_run history-count 2>/dev/null)" && is_integer "$out"; then
        HISTORY_COUNT="$out"
    fi
    printf '%s' "${HISTORY_COUNT:-0}"
}

history_list() {
    local limit="${1:-10}"
    is_integer "$limit" || limit=10
    [ "$STORAGE_OK" = "1" ] || return 1
    local out line time intent user ai count=0
    if ! out="$(storage_run history-list "$limit" 2>/dev/null)"; then
        ui_error "[KRNL] Could not read history."
        return 1
    fi
    if [ -z "$out" ]; then
        ui_info "[KRNL] No conversation history yet."
        return 1
    fi
    ui_section "[ CONVERSATION HISTORY ]"
    while IFS=$'\t' read -r time intent user ai; do
        [ -z "$time" ] && continue
        printf '  %s%s%s  %s[%s]%s\n' "$C_DIM" "$time" "$C_RESET" "$C_DIM" "$intent" "$C_RESET"
        printf '    %sYOU%s   %s\n' "$C_GREEN" "$C_RESET" "$user"
        printf '    %sKRNL%s  %s\n' "$C_MAGENTA" "$C_RESET" "$ai"
        count=$((count + 1))
    done <<< "$out"
    ui_muted_status "  ${count} exchange(s) shown."
    return 0
}
