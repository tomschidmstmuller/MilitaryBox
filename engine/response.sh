#!/usr/bin/env bash
# Rule-based response engine: intent recognition, context, memory retrieval,
# randomized variations, and an optional external-LLM hook.

REPLY=""
INTENT=""
TOPIC=""
XP_AWARD=0
STRESS_AWARD=0
CHAT_MODE="standard"
CHAT_EXIT_REQUESTED=0

GREETING_QUESTIONS=(
    "How are you running today?"
    "How is your emotional OS holding up?"
    "What is the vibe check saying?"
    "How are the feels running?"
)

response_generate() {
    local input="${1-}"
    local lower="${input,,}"
    local mood reflected

    REPLY=""
    INTENT="fallback"
    TOPIC=""
    XP_AWARD=1
    STRESS_AWARD=0
    CHAT_EXIT_REQUESTED=0

    if [ -z "$(trim "$lower")" ]; then
        pick_from KRNL_ACK
        REPLY="$REPLY"
        XP_AWARD=0
        response_finish "$input" "empty" 0 0 ""
        return 0
    fi

    # ---- ELIZA mode -------------------------------------------------------
    if [ "$CHAT_MODE" = "eliza" ]; then
        eliza_respond "$input"
        REPLY="$ELIZA_REPLY"
        if [ "$ELIZA_LEAVE" = "1" ]; then
            CHAT_MODE="standard"
            INTENT="eliza_exit"
            TOPIC=""
        else
            INTENT="eliza"
            TOPIC="eliza"
        fi
        XP_AWARD=2
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi

    # ---- Mood follow-up ---------------------------------------------------
    if [ "$CTX_EXPECT" = "mood" ]; then
        mood="$(context_mood_of "$lower" 2>/dev/null || true)"
        if [ -n "$mood" ]; then
            case "$mood" in
                positive) pick_from POOKIE_MOOD_POSITIVE ;;
                negative) pick_from POOKIE_MOOD_NEGATIVE; STRESS_AWARD=1 ;;
                neutral)  pick_from POOKIE_MOOD_NEUTRAL ;;
            esac
            REPLY="$REPLY"
            INTENT="mood_${mood}"
            TOPIC="stress"
            XP_AWARD=2
            context_consume_mood
            response_finish "$input" "$INTENT" "$XP_AWARD" "$STRESS_AWARD" "$TOPIC"
            return 0
        fi
        context_consume_mood
    fi

    # ---- Exit / farewell --------------------------------------------------
    if has_word "$lower" bye goodbye farewell exit quit; then
        if has_word "$lower" bye goodbye farewell; then
            pick_from POOKIE_BYE
        else
            pick_from KRNL_GOODBYE
        fi
        REPLY="$REPLY"
        CHAT_EXIT_REQUESTED=1
        INTENT="exit"
        XP_AWARD=1
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 ""
        return 0
    fi

    # ---- How are you? -----------------------------------------------------
    if has_phrase "$lower" "how are you" "how're you" "how is it going" \
        "how's it going" "how are things" "how you doing" "how do you feel"; then
        local lines=(
            "Running clean on local power, Commander. More importantly: ${GREETING_QUESTIONS[RANDOM % ${#GREETING_QUESTIONS[@]}]}"
            "All subsystems nominal. Slightly dramatic, but operational. How are you running today?"
            "No cloud, no API key, no existential dependency on a data centre. How is your side of the terminal?"
        )
        REPLY="${lines[RANDOM % ${#lines[@]}]}"
        INTENT="how_are_you"
        XP_AWARD=1
        context_expect_mood
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 ""
        return 0
    fi

    # ---- Greetings --------------------------------------------------------
    if has_word "$lower" hello hi hey yo howdy greetings || \
        has_phrase "$lower" "good morning" "good afternoon" "good evening"; then
        local greeting question
        pick_from POOKIE_GREETING
        greeting="$REPLY"
        pick_from GREETING_QUESTIONS
        question="$REPLY"
        REPLY="${greeting} ${question}"
        INTENT="greeting"
        XP_AWARD=2
        context_expect_mood
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 ""
        return 0
    fi

    # ---- Identity and lineage --------------------------------------------
    if has_phrase "$lower" "who are you" "what are you" "your name" "what is krnl" \
        "what is pookiegpt" "tell me about yourself"; then
        pick_from KRNL_IDENTITY
        REPLY="$REPLY"
        INTENT="identity"
        TOPIC="identity"
        XP_AWARD=2
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi
    if has_phrase "$lower" "who made you" "who created you" "creator" "larvene" \
        "pookiegpt" "eliza" "legacy" "py_chatbox" "python version"; then
        pick_from KRNL_CREATOR
        REPLY="$REPLY"
        INTENT="creator"
        TOPIC="identity"
        XP_AWARD=2
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi
    if has_phrase "$lower" "what can you do" "capabilities" "what do you do" \
        "commands" "how do you work" "are you an llm" "are you chatgpt" \
        "what is an intent" "how do you respond"; then
        pick_from KRNL_CAPABILITY
        REPLY="$REPLY"
        INTENT="capability"
        TOPIC="identity"
        XP_AWARD=2
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi

    # ---- Status -----------------------------------------------------------
    if has_word "$lower" status rank xp level; then
        profile_rank_info
        if [ "$RANK_AT_MAX" = "1" ]; then
            REPLY="Rank: ${PROFILE_RANK} | XP: ${PROFILE_XP} | MAX RANK reached | Messages: ${PROFILE_MESSAGES} | Memory: $(memory_count) fact(s)."
        else
            REPLY="Rank: ${PROFILE_RANK} | XP: ${PROFILE_XP} | Next: ${RANK_NEXT} at ${RANK_NEXT_XP} XP (${RANK_REMAINING} to go) | Messages: ${PROFILE_MESSAGES} | Memory: $(memory_count) fact(s)."
        fi
        INTENT="status"
        XP_AWARD=1
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 ""
        return 0
    fi

    # ---- Remember ---------------------------------------------------------
    if [[ "$input" =~ ^[Rr]emember[[:space:]]+(.+)$ ]] || has_phrase "$lower" "remember that "; then
        local fact=""
        if [[ "$input" =~ ^[Rr]emember[[:space:]]+(.+)$ ]]; then
            fact="${BASH_REMATCH[1]}"
        else
            fact="${input#*remember that }"
        fi
        fact="$(squash_whitespace "$fact")"
        if [[ "${fact,,}" == that\ * ]]; then
            fact="${fact:5}"
        fi
        if [ -z "$fact" ]; then
            REPLY="What should I remember? Use /remember <text> or say 'remember that ...'."
            INTENT="memory_hint"
            XP_AWARD=1
        elif memory_add "$fact" "chat"; then
            if [ "$MEMORY_DUPLICATE" = "1" ]; then
                REPLY="I already have that one, Commander (memory #${MEMORY_LAST_ID})."
            else
                REPLY="Stored as memory #${MEMORY_LAST_ID}: ${fact}"
            fi
            INTENT="memory_add"
            TOPIC="memory"
            XP_AWARD=4
        else
            REPLY="I could not write that to memory. Check the storage backend with /status."
            INTENT="memory_error"
            XP_AWARD=0
        fi
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi

    # ---- Memory questions -------------------------------------------------
    if has_phrase "$lower" "what do you remember" "what do you know about me" \
        "my memories" "show memory" "recall" "memory bank" \
        || has_word "$lower" memory memories; then
        response_memory_summary
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi

    # ---- Time / date ------------------------------------------------------
    if has_phrase "$lower" "what time" "what date" "what day" "current time" \
        "today's date" "todays date"; then
        REPLY="Local clock says: $(date '+%A, %d %B %Y at %H:%M')."
        INTENT="time"
        XP_AWARD=1
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 ""
        return 0
    fi

    # ---- Weather ----------------------------------------------------------
    if has_word "$lower" weather rain snow sunny; then
        REPLY="I am offline by design, Commander. I have no weather feed. Check your window or a local forecast; I can still help with code, stress, or memory."
        INTENT="weather_offline"
        XP_AWARD=1
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 ""
        return 0
    fi

    # ---- Safe arithmetic --------------------------------------------------
    if response_try_math "$input"; then
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 ""
        return 0
    fi

    # ---- Emotional / practical topics ------------------------------------
    if has_word "$lower" stressed stress anxious anxiety depressed depression \
        sad tired exhausted burnout overwhelmed lonely panic; then
        pick_from POOKIE_STRESS
        REPLY="$REPLY"
        INTENT="stress"
        TOPIC="stress"
        XP_AWARD=3
        STRESS_AWARD=1
        response_finish "$input" "$INTENT" "$XP_AWARD" "$STRESS_AWARD" "$TOPIC"
        return 0
    fi
    if has_word "$lower" school homework exam study studying class teacher \
        assignment deadline university college; then
        pick_from POOKIE_SCHOOL
        REPLY="$REPLY"
        INTENT="school"
        TOPIC="school"
        XP_AWARD=3
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi
    if has_word "$lower" code coding python javascript programming program \
        bug debug debugging compile compiler error stack syntax git; then
        pick_from POOKIE_CODE
        REPLY="$REPLY"
        INTENT="code"
        TOPIC="code"
        XP_AWARD=3
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi
    if has_phrase "$lower" "meaning of life" "existential" "the universe" \
        "why are we here" "what is the point"; then
        pick_from POOKIE_EXISTENTIAL
        REPLY="$REPLY"
        INTENT="existential"
        TOPIC="existential"
        XP_AWARD=2
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi

    # ---- Jokes / thanks / small talk -------------------------------------
    if has_word "$lower" joke jokes funny laugh; then
        pick_from POOKIE_JOKES
        REPLY="$REPLY"
        INTENT="joke"
        TOPIC="joke"
        XP_AWARD=2
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi
    if has_word "$lower" thanks thank; then
        pick_from POOKIE_THANKS
        REPLY="$REPLY"
        INTENT="thanks"
        XP_AWARD=1
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 ""
        return 0
    fi

    # ---- Follow-up --------------------------------------------------------
    if context_is_followup "$lower" && [ -n "$CTX_TOPIC" ]; then
        response_followup
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi

    # ---- Short acknowledgement ------------------------------------------
    case "$lower" in
        ok|okay|cool|nice|sure|yeah|yep|no|nope|lol|haha|heh|hm|hmm|fine|alright)
            if [ -n "$CTX_TOPIC" ]; then
                pick_from KRNL_ACK
                REPLY="$REPLY We were on ${CTX_TOPIC}. Want to keep going or switch?"
            else
                pick_from KRNL_ACK
                REPLY="$REPLY"
            fi
            INTENT="ack"
            XP_AWARD=1
            response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$CTX_TOPIC"
            return 0
            ;;
    esac

    # ---- Memory retrieval before fallback --------------------------------
    local mem_line mem_id mem_created mem_text
    mem_line="$(memory_search "$input" 2>/dev/null | head -n 1 || true)"
    if [ -n "$mem_line" ]; then
        IFS=$'\t' read -r mem_id mem_created mem_text <<< "$mem_line"
        REPLY="I remember you told me: ${mem_text} (memory #${mem_id}). Want to build on that?"
        INTENT="memory_recall"
        TOPIC="memory"
        XP_AWARD=2
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
        return 0
    fi

    # ---- Optional external LLM, then ELIZA-style fallback ----------------
    if response_llm_optional "$input"; then
        INTENT="llm"
        XP_AWARD=1
        response_finish "$input" "$INTENT" "$XP_AWARD" 0 ""
        return 0
    fi

    if (( RANDOM % 2 == 0 )); then
        reflected="$(eliza_reflect "$input")"
        if [ -n "$reflected" ] && [ "$reflected" != "$input" ]; then
            REPLY="You say ${reflected}. Tell me more about that."
            INTENT="reflection"
            TOPIC="reflection"
            XP_AWARD=1
            response_finish "$input" "$INTENT" "$XP_AWARD" 0 "$TOPIC"
            return 0
        fi
    fi

    if has_word "$lower" krnl pookie assistant; then
        pick_from KRNL_FALLBACK
    else
        pick_from POOKIE_FALLBACK
    fi
    REPLY="$REPLY"
    INTENT="fallback"
    XP_AWARD=1
    response_finish "$input" "$INTENT" "$XP_AWARD" 0 ""
    return 0
}

# ---------------------------------------------------------------------------
# Post-processing: XP, promotion notice, persistence, context
# ---------------------------------------------------------------------------

response_finish() {
    local input="$1" intent="$2" xp="${3:-0}" stress="${4:-0}" topic="${5:-}"
    is_integer "$xp" || xp=0
    is_integer "$stress" || stress=0

    REPLY="$(format_reply "$REPLY")"

    if (( xp > 0 || stress > 0 )); then
        profile_bump "$xp" "$stress"
        if [ "${PROFILE_PROMOTED:-0}" = "1" ]; then
            local saved="$REPLY" note
            pick_from KRNL_PROMOTION
            note="$(format_reply "$REPLY")"
            note="${note//\{old_rank\}/$PROFILE_OLD_RANK}"
            REPLY="${saved}"$'\n\n'"${note}"
        fi
    fi

    context_record "$input" "$REPLY" "$intent" "$topic"
    history_add "$input" "$REPLY" "$intent"
    return 0
}

# ---------------------------------------------------------------------------
# Follow-ups that build on the current topic
# ---------------------------------------------------------------------------

response_followup() {
    case "$CTX_TOPIC" in
        school)
            pick_from POOKIE_FOLLOWUP_SCHOOL
            REPLY="$REPLY"
            INTENT="school_followup"
            XP_AWARD=2
            ;;
        code)
            pick_from POOKIE_FOLLOWUP_CODE
            REPLY="$REPLY"
            INTENT="code_followup"
            XP_AWARD=2
            ;;
        stress|mood_negative)
            pick_from POOKIE_FOLLOWUP_STRESS
            REPLY="$REPLY"
            INTENT="stress_followup"
            XP_AWARD=2
            STRESS_AWARD=1
            ;;
        joke)
            pick_from POOKIE_FOLLOWUP_JOKE
            REPLY="$REPLY"
            INTENT="joke_followup"
            XP_AWARD=1
            ;;
        memory|memory_recall)
            pick_from POOKIE_FOLLOWUP_MEMORY
            REPLY="$REPLY"
            INTENT="memory_followup"
            XP_AWARD=1
            ;;
        existential)
            pick_from POOKIE_EXISTENTIAL
            REPLY="$REPLY"
            INTENT="existential_followup"
            XP_AWARD=1
            ;;
        identity)
            pick_from KRNL_CAPABILITY
            REPLY="$REPLY"
            INTENT="identity_followup"
            XP_AWARD=1
            ;;
        reflection)
            REPLY="I am still listening. What part of it matters most to you right now?"
            INTENT="reflection_followup"
            XP_AWARD=1
            ;;
        *)
            REPLY="Let us keep going. Which part of ${CTX_TOPIC} should we look at next?"
            INTENT="generic_followup"
            XP_AWARD=1
            ;;
    esac
    TOPIC="$CTX_TOPIC"
    return 0
}

# ---------------------------------------------------------------------------
# Memory summary
# ---------------------------------------------------------------------------

response_memory_summary() {
    local out line id created text shown=0
    INTENT="memory_summary"
    TOPIC="memory"
    XP_AWARD=2

    if ! out="$(storage_run memory-list 2>/dev/null)"; then
        REPLY="I cannot reach the memory bank right now. Check /status for the storage backend."
        XP_AWARD=0
        return 0
    fi
    if [ -z "$out" ]; then
        REPLY="My memory bank is empty, Commander. Say 'remember that ...' or use /remember <text>."
        return 0
    fi
    REPLY="Here is what I have stored locally:"
    while IFS=$'\t' read -r id created text; do
        [ -z "$id" ] && continue
        REPLY+=$'\n'"  #${id}  ${text}"
        shown=$((shown + 1))
        (( shown >= 8 )) && break
    done <<< "$out"
    local total
    total="$(memory_count)"
    if (( total > shown )); then
        REPLY+=$'\n'"  ... and $((total - shown)) more. Use /memory to see everything."
    fi
    return 0
}

# ---------------------------------------------------------------------------
# Deterministic arithmetic (no eval, digits and operators only)
# ---------------------------------------------------------------------------

response_try_math() {
    local input="$1" expr left op right result lower_expr
    expr="$(trim "$input")"
    expr="${expr%\?}"
    lower_expr="${expr,,}"
    case "$lower_expr" in
        "what is "*)      expr="${expr:8}" ;;
        "what's "*)       expr="${expr:7}" ;;
        "whats "*)        expr="${expr:6}" ;;
        "calculate "*)    expr="${expr:10}" ;;
        "calculate:"*)    expr="${expr:10}" ;;
        "compute "*)      expr="${expr:8}" ;;
        "solve "*)        expr="${expr:6}" ;;
        "math "*)         expr="${expr:5}" ;;
        "how much is "*)  expr="${expr:12}" ;;
    esac
    expr="${expr//x/*}"
    expr="${expr//X/*}"
    expr="${expr// /}"

    [[ "$expr" =~ ^(-?[0-9]+)([-+*/%])(-?[0-9]+)$ ]] || return 1
    left="${BASH_REMATCH[1]}"
    op="${BASH_REMATCH[2]}"
    right="${BASH_REMATCH[3]}"

    case "$op" in
        +) result=$((left + right)) ;;
        -) result=$((left - right)) ;;
        '*') result=$((left * right)) ;;
        /)
            if (( right == 0 )); then
                REPLY="Division by zero: the one error every species agrees on."
                INTENT="math_div_zero"
                XP_AWARD=1
                return 0
            fi
            result=$((left / right))
            ;;
        %)
            if (( right == 0 )); then
                REPLY="Modulo by zero is undefined. Even the terminal refuses that one."
                INTENT="math_div_zero"
                XP_AWARD=1
                return 0
            fi
            result=$((left % right))
            ;;
    esac
    REPLY="${left} ${op} ${right} = ${result}"
    INTENT="math"
    XP_AWARD=1
    return 0
}

# ---------------------------------------------------------------------------
# Optional external LLM hook (disabled unless explicitly configured)
# ---------------------------------------------------------------------------

response_llm_configured() {
    [ "${LLM_ENABLED:-0}" = "1" ] || return 1
    [ -n "${LLM_ENDPOINT:-}" ] || return 1
    command -v curl >/dev/null 2>&1 || return 1
    return 0
}

response_llm_optional() {
    local input="$1"
    response_llm_configured || return 1

    local api_key="" payload response
    if [ -n "${LLM_API_KEY_ENV:-}" ]; then
        api_key="${!LLM_API_KEY_ENV-}"
    fi

    # Build JSON with the helper so quotes/newlines are safely escaped.
    local escaped
    escaped="$(storage_run json-escape "$input" 2>/dev/null)" || return 1
    payload="{\"model\":\"${LLM_MODEL:-local}\",\"messages\":[{\"role\":\"system\",\"content\":\"You are KRNL AI, a terse terminal assistant. Reply in under 80 words.\"},{\"role\":\"user\",\"content\":${escaped}}]}"

    local -a curl_args=(-sS --max-time "${LLM_TIMEOUT:-20}" -H "Content-Type: application/json")
    [ -n "$api_key" ] && curl_args+=(-H "Authorization: Bearer ${api_key}")
    curl_args+=(-d "$payload" "$LLM_ENDPOINT")

    response="$(curl "${curl_args[@]}" 2>/dev/null)" || return 1
    [ -n "$response" ] || return 1
    printf '%s' "$response" | storage_run llm-parse >/dev/null 2>&1 || return 1
    REPLY="$(printf '%s' "$response" | storage_run llm-parse 2>/dev/null)"
    [ -n "$REPLY" ] || return 1
    return 0
}
