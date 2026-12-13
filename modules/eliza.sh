#!/usr/bin/env bash
# A compact, Bash-native echo of the original ELIZA behaviour. This is not the
# full 1960s script engine (that remains in source/), but it preserves the
# reflective questioning style and the pronoun-swapping trick.

ELIZA_REPLY=""
ELIZA_LEAVE=0

ELIZA_FALLBACK=(
    "Please go on."
    "I see. Tell me more about that."
    "What does that bring up for you?"
    "Can you say that another way?"
    "Why do you think that is?"
    "Let us stay with that for a moment."
    "What would you like me to understand about it?"
)

ELIZA_YES=(
    "You seem certain. Can you elaborate?"
    "I see. What follows from that?"
    "Why is that important to you?"
)

ELIZA_NO=(
    "Why not?"
    "What would make it different?"
    "Are you sure? Tell me more."
)

ELIZA_GREETINGS=(
    "Hello. What seems to be the problem?"
    "How do you do. Please tell me what is on your mind."
    "Hello. I am listening."
)

eliza_reflect() {
    local input="${1-}"
    local word lower punct
    local out=""
    for word in $input; do
        lower="${word,,}"
        punct=""
        if [[ "$lower" =~ ^(.+)([[:punct:]]+)$ ]]; then
            lower="${BASH_REMATCH[1]}"
            punct="${BASH_REMATCH[2]}"
        fi
        case "$lower" in
            i) lower="you" ;;
            me) lower="you" ;;
            my) lower="your" ;;
            mine) lower="yours" ;;
            am) lower="are" ;;
            i\'m) lower="you are" ;;
            you) lower="I" ;;
            your) lower="my" ;;
            yours) lower="mine" ;;
            are) lower="am" ;;
            was) lower="were" ;;
            you\'re) lower="I am" ;;
        esac
        out+="${lower}${punct} "
    done
    printf '%s' "${out% }"
}

eliza_respond() {
    local input="${1-}"
    local lower="${input,,}"
    local capture reflected
    ELIZA_LEAVE=0
    ELIZA_REPLY=""

    if has_word "$lower" bye goodbye farewell; then
        ELIZA_REPLY="Goodbye. Thank you for talking to me. Returning to standard KRNL mode."
        ELIZA_LEAVE=1
        return 0
    fi
    if has_word "$lower" hello hi hey yo; then
        pick_from ELIZA_GREETINGS
        ELIZA_REPLY="$REPLY"
        return 0
    fi

    if [[ "$lower" =~ ^i[[:space:]]+am[[:space:]]+(.+)$ ]]; then
        capture="${BASH_REMATCH[1]}"
        ELIZA_REPLY="How long have you been ${capture}?"
    elif [[ "$lower" =~ ^i[[:space:]]+feel[[:space:]]+(.+)$ ]]; then
        capture="${BASH_REMATCH[1]}"
        ELIZA_REPLY="Why do you feel ${capture}?"
    elif [[ "$lower" =~ ^i[[:space:]]+want[[:space:]]+(.+)$ ]]; then
        capture="${BASH_REMATCH[1]}"
        ELIZA_REPLY="What would it mean to you if you got ${capture}?"
    elif [[ "$lower" =~ ^i[[:space:]]+need[[:space:]]+(.+)$ ]]; then
        capture="${BASH_REMATCH[1]}"
        ELIZA_REPLY="Would it help if you got ${capture}?"
    elif [[ "$lower" =~ ^i[[:space:]]+(cannot|can\'t)[[:space:]]+(.+)$ ]]; then
        capture="${BASH_REMATCH[2]}"
        ELIZA_REPLY="What makes you think you cannot ${capture}?"
    elif [[ "$lower" =~ ^my[[:space:]]+(.+)$ ]]; then
        capture="${BASH_REMATCH[1]}"
        ELIZA_REPLY="Tell me more about your ${capture}."
    elif [[ "$lower" =~ ^you[[:space:]]+are[[:space:]]+(.+)$ ]]; then
        capture="${BASH_REMATCH[1]}"
        ELIZA_REPLY="Why do you think I am ${capture}?"
    elif [[ "$lower" =~ ^are[[:space:]]+you[[:space:]]+(.+)$ ]]; then
        capture="${BASH_REMATCH[1]}"
        ELIZA_REPLY="Why does it matter whether I am ${capture}?"
    elif [[ "$lower" =~ ^can[[:space:]]+you[[:space:]]+(.+)$ ]]; then
        capture="${BASH_REMATCH[1]}"
        ELIZA_REPLY="You are asking me to ${capture}. What would that change?"
    elif [[ "$lower" =~ ^why[[:space:]]+(.+)$ ]]; then
        capture="${BASH_REMATCH[1]}"
        ELIZA_REPLY="Why do you think ${capture}?"
    elif [[ "$lower" =~ ^(yes|yeah|yep|sure)$ ]]; then
        pick_from ELIZA_YES
        ELIZA_REPLY="$REPLY"
    elif [[ "$lower" =~ ^(no|nope|nah)$ ]]; then
        pick_from ELIZA_NO
        ELIZA_REPLY="$REPLY"
    else
        reflected="$(eliza_reflect "$input")"
        if [ -n "$reflected" ] && [ "$reflected" != "$input" ]; then
            ELIZA_REPLY="You say ${reflected}. Tell me more about that."
        else
            pick_from ELIZA_FALLBACK
            ELIZA_REPLY="$REPLY"
        fi
    fi
    return 0
}
