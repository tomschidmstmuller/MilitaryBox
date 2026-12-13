#!/usr/bin/env bash
# KRNL voice and status rendering.

KRNL_GREETING=(
    "KRNL online. All local subsystems nominal."
    "Commander on deck. Rule engine warm, storage linked, no cloud dependency."
    "Terminal link established. I am awake and reasonably well behaved."
    "KRNL AI reporting. Offline, persistent, and ready for a directive."
)

KRNL_IDENTITY=(
    "I am KRNL AI: a Bash-orchestrated, rule-based terminal assistant. PookieGPT supplies the personality, ELIZA supplies the reflection, and KRNL supplies the discipline."
    "KRNL is the shell around three old ideas: PookieGPT's voice, ELIZA's reflective questioning, and a tactical rank system. No LLM is pretending to be me."
    "I am a local assistant, not a language model. I recognise intents, retrieve memories, and answer from scripts stored in this repository."
    "KRNL AI: part terminal UI, part rule engine, part persistent notebook. I work without an API key or internet connection."
)

KRNL_CREATOR=(
    "This lineage comes from Larvene Jafem's Py_Chatbox: PookieGPT, the KRNL cadet simulator, and a full ELIZA implementation. The Bash front-end is the new layer."
    "The original Python chatbox lives in source/. The terminal you are using now is the Bash migration, with the same rank and memory ideas."
    "PookieGPT, KRNL, and ELIZA are all preserved here. The new interface is Bash; the JSON helper is the only supporting runtime."
)

KRNL_CAPABILITY=(
    "I can chat with keyword intents, reflect like ELIZA, remember facts, show history, track XP and rank, and run the terminal command set."
    "Useful things: /remember, /memory, /forget, /history, /status, /reset, /eliza, /clear, /exit. Conversation works without commands too."
    "I handle greetings, mood checks, coding and school stress, simple arithmetic, memory recall, jokes, and status. I do not browse the web."
    "Ask me about code, school, stress, the project, or your stored memories. Type /help for the command list."
)

KRNL_FALLBACK=(
    "Command received. I did not find a matching intent."
    "Processing request. The rule table has no confident match."
    "Input acknowledged. Say more, or ask about code, school, stress, memory, or status."
    "No intent matched. I can still reflect, but a clearer keyword will help."
    "Directive unclear. Rephrase it or type /help."
)

KRNL_ACK=(
    "Acknowledged."
    "Copy that."
    "Directive received."
    "Noted."
    "Standing by."
)

KRNL_GOODBYE=(
    "Session terminated. Progress saved. Power down when ready."
    "KRNL signing off. Memory and history remain on disk."
    "Terminal link closing. Come back when the next directive arrives."
    "Powering down the interactive loop. Your data is safe."
)

KRNL_PROMOTION=(
    "Promotion recorded: {old_rank} -> {rank}. XP: {xp}."
    "Rank threshold crossed. You are now {rank}."
    "Command recognises the new rank: {rank}. Keep going."
)

krnl_status_panel() {
    local xp="${PROFILE_XP:-0}"
    local progress="${RANK_PROGRESS:-0}"
    local filled=$((progress / 10))
    (( filled > 10 )) && filled=10
    (( filled < 0 )) && filled=0
    local bar
    bar="$(repeat_char '█' "$filled")$(repeat_char '░' "$((10 - filled))")"
    local next_line
    if [ "${RANK_AT_MAX:-0}" = "1" ]; then
        next_line="MAX RANK"
    else
        next_line="${RANK_NEXT} at ${RANK_NEXT_XP} XP (${RANK_REMAINING} to go)"
    fi
    printf '%s╭─ SYSTEM STATUS ──────────────────────────╮%s\n' "$C_CYAN" "$C_RESET"
    printf '  %sCallsign%s : %s\n' "$C_DIM" "$C_RESET" "$PROFILE_NAME"
    printf '  %sTitle%s    : %s\n' "$C_DIM" "$C_RESET" "$PROFILE_TITLE"
    printf '  %sRank%s     : %s%s%s (%s XP)\n' "$C_DIM" "$C_RESET" "$C_YELLOW" "$PROFILE_RANK" "$C_RESET" "$xp"
    printf '  %sProgress%s : %s %s%%\n' "$C_DIM" "$C_RESET" "$bar" "$progress"
    printf '  %sNext%s     : %s\n' "$C_DIM" "$C_RESET" "$next_line"
    printf '  %sMessages%s : %s\n' "$C_DIM" "$C_RESET" "$PROFILE_MESSAGES"
    printf '  %sStress%s   : %s\n' "$C_DIM" "$C_RESET" "$PROFILE_STRESS"
    printf '  %sMemory%s   : %s fact(s)\n' "$C_DIM" "$C_RESET" "$(memory_count)"
    printf '  %sHistory%s  : %s exchange(s)\n' "$C_DIM" "$C_RESET" "$(history_count)"
    printf '  %sSession%s  : %s turn(s)\n' "$C_DIM" "$C_RESET" "${CTX_TURNS:-0}"
    printf '  %sBackend%s  : %s\n' "$C_DIM" "$C_RESET" "$(storage_label)"
    printf '  %sMode%s     : %s\n' "$C_DIM" "$C_RESET" "${CHAT_MODE:-standard}"
    printf '%s╰──────────────────────────────────────────╯%s\n' "$C_CYAN" "$C_RESET"
}
