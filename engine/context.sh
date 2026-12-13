#!/usr/bin/env bash
# Short-lived conversational context. This is deliberately session-only; durable
# facts live in memory.json/history.json.

CTX_TURNS=0
CTX_PREV_INTENT=""
CTX_INTENT=""
CTX_TOPIC=""
CTX_EXPECT=""
CTX_LAST_USER=""
CTX_LAST_REPLY=""

context_reset() {
    CTX_TURNS=0
    CTX_PREV_INTENT=""
    CTX_INTENT=""
    CTX_TOPIC=""
    CTX_EXPECT=""
    CTX_LAST_USER=""
    CTX_LAST_REPLY=""
}

context_record() {
    local user="$1" reply="$2" intent="$3" topic="${4:-}"
    CTX_PREV_INTENT="$CTX_INTENT"
    CTX_INTENT="$intent"
    CTX_LAST_USER="$user"
    CTX_LAST_REPLY="$reply"
    [ -n "$topic" ] && CTX_TOPIC="$topic"
    CTX_TURNS=$((CTX_TURNS + 1))
}

context_expect_mood() {
    CTX_EXPECT="mood"
}

context_consume_mood() {
    CTX_EXPECT=""
}

context_is_followup() {
    local lower="$1"
    case "$lower" in
        why|why\ *|how|how\ *|really|really\?|and|and\?|then|then\?|more|\
        tell\ me\ more|go\ on|elaborate|explain|explain\ *|what\ do\ you\ mean|\
        can\ you\ explain*|huh|okay\ and*|ok\ and*)
            return 0
            ;;
    esac
    has_phrase "$lower" "tell me more" "go on" "what do you mean" "how so" "why is that" "and then"
}

context_mood_of() {
    local lower="$1"
    if has_word "$lower" good great fine okay ok amazing wonderful happy excited; then
        printf 'positive'
        return 0
    fi
    if has_word "$lower" bad sad tired stressed anxious depressed awful terrible horrible lonely overwhelmed exhausted burnout; then
        printf 'negative'
        return 0
    fi
    if has_word "$lower" meh neutral okay-ish whatever numb; then
        printf 'neutral'
        return 0
    fi
    return 1
}
