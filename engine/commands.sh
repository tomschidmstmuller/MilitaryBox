#!/usr/bin/env bash
# Slash-command dispatcher. Commands are handled entirely separately from the
# conversation engine: they never reach the intent parser.

COMMAND_EXIT=0

command_dispatch() {
    local raw="${1-}"
    local name arg
    COMMAND_EXIT=0

    # Strip the leading slash and split the first word off.
    raw="${raw#/}"
    name="${raw%% *}"
    arg=""
    if [[ "$raw" == *" "* ]]; then
        arg="$(trim "${raw#* }")"
    fi
    name="$(to_lower "$name")"

    case "$name" in
        help|h|\?)      command_help ;;
        clear|cls)      command_clear ;;
        exit|quit|q)    command_exit ;;
        status|stats)   command_status ;;
        memory|memories) command_memory ;;
        remember|rem)   command_remember "$arg" ;;
        forget|del)     command_forget "$arg" ;;
        history|log)    command_history "$arg" ;;
        reset)          command_reset "$arg" ;;
        eliza)          command_eliza "$arg" ;;
        name|callme)    command_name "$arg" ;;
        about|version)  command_about ;;
        config)         command_config ;;
        save)           command_save ;;
        *)
            ui_error "[KRNL] Unknown command: /${name}"
            ui_info "Type /help to see the available commands."
            ;;
    esac
    return 0
}

command_help() {
    ui_section "[ COMMAND REFERENCE ]"
    cat <<'EOF'
  /help              Show this command list
  /status            Profile, rank, XP, memory and history summary
  /memory            List every stored fact
  /remember <text>   Store a fact in persistent memory
  /forget <id|last>  Remove one fact by id
  /history [n]       Show the last n exchanges (default 10)
  /clear             Clear the terminal screen
  /reset             Reset XP, memory and history (asks first)
  /eliza [exit]      Enter or leave reflective ELIZA mode
  /name <name>       Change the callsign shown in the UI
  /config            Show effective configuration
  /save              Force a storage write and verify it
  /about             Version and project lineage
  /exit              Save and leave

Conversation needs no slash: ask about code, school, stress, jokes,
your memories, or the project. Progress is saved automatically.
EOF
    ui_info "Tip: Ctrl+C interrupts input, Ctrl+D exits cleanly."
}

command_clear() {
    if [ "${KRNL_QUIET:-0}" = "1" ] || [ ! -t 1 ]; then
        ui_info "[KRNL] /clear requested (screen clearing skipped in this session)."
        return 0
    fi
    ui_clear
    ui_small_banner
    ui_info "Profile: ${PROFILE_NAME} | Rank: ${PROFILE_RANK} | XP: ${PROFILE_XP}"
}

command_exit() {
    local goodbye
    pick_from POOKIE_BYE
    goodbye="$(format_reply "$REPLY")"
    ui_assistant "$goodbye"
    COMMAND_EXIT=1
}

command_status() {
    profile_rank_info
    krnl_status_panel
    if [ "$STORAGE_OK" != "1" ]; then
        ui_warn "  Storage backend unavailable: progress is session-only."
    fi
    if [ -n "${PROFILE_STUDY}${PROFILE_GOAL}" ]; then
        printf '\n'
        [ -n "$PROFILE_STUDY" ] && ui_info "  Study : ${PROFILE_STUDY}"
        [ -n "$PROFILE_GOAL" ] && ui_info "  Goal  : ${PROFILE_GOAL}"
    fi
}

command_memory() {
    memory_list
}

command_remember() {
    local text="$1"
    text="$(squash_whitespace "$text")"
    if [ -z "$text" ]; then
        ui_error "[KRNL] Usage: /remember <text>"
        return 0
    fi
    if [ "$STORAGE_OK" != "1" ]; then
        ui_error "[KRNL] Storage is unavailable; cannot persist that fact."
        return 0
    fi
    if memory_add "$text" "command"; then
        if [ "$MEMORY_DUPLICATE" = "1" ]; then
            ui_info "[KRNL] Already stored as memory #${MEMORY_LAST_ID}."
        else
            ui_success "[KRNL] Stored memory #${MEMORY_LAST_ID}."
        fi
    else
        ui_error "[KRNL] Could not store that memory (limit reached or write failed)."
        ui_info "Remove one with /forget <id>, or inspect /config."
    fi
}

command_forget() {
    local id="$1"
    if [ -z "$id" ]; then
        ui_error "[KRNL] Usage: /forget <id|last>"
        return 0
    fi
    if [ "$STORAGE_OK" != "1" ]; then
        ui_error "[KRNL] Storage is unavailable."
        return 0
    fi
    if memory_forget "$id"; then
        ui_success "[KRNL] Memory removed."
    else
        ui_warn "[KRNL] No memory matched '${id}'. Use /memory to see ids."
    fi
}

command_history() {
    local limit="${1:-${HISTORY_DISPLAY_LIMIT:-10}}"
    if [ -n "$limit" ] && ! is_integer "$limit"; then
        ui_error "[KRNL] Usage: /history [number]"
        return 0
    fi
    history_list "$limit"
}

command_reset() {
    local answer="$1"
    ui_warn "[KRNL] /reset wipes XP, rank progress, memory and conversation history."
    ui_warn "        Callsign, study/goal fields and configuration are kept."
    if [ "$answer" != "confirm" ] && [ "$answer" != "yes" ]; then
        printf '        Type /reset confirm to proceed: '
        local typed=""
        IFS= read -r typed || typed=""
        typed="$(to_lower "$(trim "$typed")")"
        if [ "$typed" != "confirm" ] && [ "$typed" != "yes" ]; then
            ui_info "[KRNL] Reset cancelled. Nothing was deleted."
            return 0
        fi
    fi
    if [ "$STORAGE_OK" != "1" ]; then
        ui_error "[KRNL] Storage is unavailable; nothing to reset."
        return 0
    fi
    if storage_run reset >/dev/null 2>&1; then
        profile_load
        context_reset
        ui_success "[KRNL] Reset complete. Fresh cadet, clean slate."
        ui_info "Profile: ${PROFILE_NAME} | Rank: ${PROFILE_RANK} | XP: ${PROFILE_XP}"
    else
        ui_error "[KRNL] Reset failed; existing data was left untouched."
    fi
}

command_eliza() {
    local arg
    arg="$(to_lower "$(trim "${1-}")")"
    if [ "$arg" = "exit" ] || [ "$arg" = "off" ] || [ "$arg" = "stop" ]; then
        CHAT_MODE="standard"
        ui_success "[KRNL] ELIZA mode disabled."
        return 0
    fi
    if [ "${ALLOW_ELIZA_MODE:-1}" != "1" ]; then
        ui_warn "[KRNL] ELIZA mode is disabled in config/settings.conf."
        return 0
    fi
    CHAT_MODE="eliza"
    ui_success "[KRNL] ELIZA mode enabled. I will reflect instead of classify."
    ui_info "Type /eliza exit or say goodbye to return to standard mode."
}

command_name() {
    local name
    name="$(squash_whitespace "${1-}")"
    if [ -z "$name" ]; then
        ui_error "[KRNL] Usage: /name <callsign>"
        return 0
    fi
    if [ "${#name}" -gt 40 ]; then
        ui_warn "[KRNL] Callsigns are limited to 40 characters."
        return 0
    fi
    if [ "$STORAGE_OK" != "1" ]; then
        PROFILE_NAME="$name"
        ui_success "[KRNL] Callsign set for this session only: ${PROFILE_NAME}"
        return 0
    fi
    local out
    if out="$(storage_run profile-set name "$name" 2>/dev/null)"; then
        profile_load
        ui_success "[KRNL] Callsign saved: ${PROFILE_NAME}"
    else
        ui_error "[KRNL] Could not save the callsign."
    fi
}

command_about() {
    ui_section "[ ABOUT ]"
    ui_info "  KRNL AI Terminal 1.0"
    ui_info "  Bash front-end for the Py_Chatbox lineage."
    ui_info "  Personalities: KRNL, PookieGPT, ELIZA."
    ui_info "  Runtime: Bash + JSON helper ($(storage_label))"
    ui_info "  Network: not required; optional LLM hook is opt-in."
    ui_info "  Legacy Python source: source/merged.py"
}

command_config() {
    ui_section "[ EFFECTIVE CONFIG ]"
    printf '  %-22s %s\n' "ASSISTANT_NAME" "$ASSISTANT_NAME"
    printf '  %-22s %s\n' "USER_LABEL" "$USER_LABEL"
    printf '  %-22s %s\n' "COLOR_MODE" "${COLOR_MODE:-auto}"
    printf '  %-22s %s\n' "TYPEWRITER" "${TYPEWRITER:-0}"
    printf '  %-22s %s\n' "HISTORY_DISPLAY_LIMIT" "${HISTORY_DISPLAY_LIMIT:-10}"
    printf '  %-22s %s\n' "MAX_INPUT_LENGTH" "${MAX_INPUT_LENGTH:-2000}"
    printf '  %-22s %s\n' "ALLOW_ELIZA_MODE" "${ALLOW_ELIZA_MODE:-1}"
    printf '  %-22s %s\n' "LLM_ENABLED" "${LLM_ENABLED:-0}"
    printf '  %-22s %s\n' "STORAGE_BACKEND" "$(storage_label)"
    printf '  %-22s %s\n' "STORAGE_DIR" "${KRNL_STORAGE_DIR:-$APP_DIR/storage}"
    printf '  %-22s %s\n' "CHAT_MODE" "$CHAT_MODE"
    if [ "$STORAGE_OK" = "1" ]; then
        local out
        if out="$(storage_run config-get 2>/dev/null)"; then
            printf '\n'
            ui_info "  JSON config (storage/config.json):"
            while IFS= read -r line; do
                [ -n "$line" ] && printf '    %s\n' "$line"
            done <<< "$out"
        fi
    fi
}

command_save() {
    if [ "$STORAGE_OK" != "1" ]; then
        ui_error "[KRNL] No storage backend is active; nothing can be saved."
        return 0
    fi
    if storage_run init >/dev/null 2>&1 && profile_load; then
        ui_success "[KRNL] Storage verified. Files are written under ${KRNL_STORAGE_DIR}."
        ui_info "Profile, memory, history and config are current."
    else
        ui_error "[KRNL] Storage verification failed."
    fi
}
