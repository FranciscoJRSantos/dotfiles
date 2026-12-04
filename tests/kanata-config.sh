#!/usr/bin/env bash
# Check the Kanata config: it must load on the installed kanata, and the
# same-hand key lists must cover every key that gets pressed while typing.
#
# The lists are what make a same-hand roll resolve as a letter instead of a
# modifier, so a missing key is a typing bug that only shows up mid-word.
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
CONFIG="$ROOT/kanata/.config/kanata/kanata.kbd"

failures=0
report() { printf '%-4s %s\n' "$1" "$2"; }
fail() { report FAIL "$1"; failures=$((failures + 1)); }

if ! command -v kanata >/dev/null 2>&1; then
    fail "kanata is not installed"
    printf '%d check(s) failed\n' "$failures" >&2
    exit 1
fi

if out=$(kanata --check -c "$CONFIG" 2>&1); then
    report ok "kanata accepts the config"
else
    fail "kanata rejects the config: $(printf '%s\n' "$out" | tail -n 3 | tr '\n' ' ')"
fi

# One defvar entry per list: "  left-hand-keys (q w e ...)". The capture is
# inside the parentheses so a wrapped or malformed line fails as missing keys
# rather than silently testing a truncated set.
keys_of() { sed -n "s/^[[:space:]]*$1 (\([^)]*\)).*/\1/p" "$CONFIG" | head -1; }
left=$(keys_of left-hand-keys)
right=$(keys_of right-hand-keys)

missing() { # <list> <key...>
    local list=$1 missing=""
    shift
    for key in "$@"; do
        case " $list " in
            *" $key "*) ;;
            *) missing="$missing $key" ;;
        esac
    done
    printf '%s' "${missing# }"
}

if [ -z "$left" ] || [ -z "$right" ]; then
    fail "could not read the hand key lists"
else
    # The lists carry the keys that are typed but never chorded on the same hand.
    left_typing=(q w e r t a s d f g z x c v b)
    right_typing=(y u i o p h j k l ";" n m "," "." "/")
    left_missing=$(missing "$left" "${left_typing[@]}")
    right_missing=$(missing "$right" "${right_typing[@]}")
    if [ -z "$left_missing" ]; then
        report ok "left hand list covers every left-hand letter"
    else
        fail "left hand list is missing:$left_missing"
    fi
    if [ -z "$right_missing" ]; then
        report ok "right hand list covers every right-hand typing key"
    else
        fail "right hand list is missing:$right_missing"
    fi

    # A listed key cancels its same-hand modifier, so chord keys must stay out or
    # Ctrl+Backspace, Ctrl+Space, Ctrl+Tab and Alt+digit stop working.
    for key in spc ret bspc tab caps grv - = "[" "]" "\\" "'" \
               1 2 3 4 5 6 7 8 9 0 \
               up down left right home end pgup pgdn del esc \
               f1 f2 f3 f4 f5 f6 f7 f8 f9 f10 f11 f12; do
        case " $left $right " in
            *" $key "*) fail "$key is chorded on the same hand and must not be listed" ;;
        esac
    done
fi

if [ "$failures" -ne 0 ]; then
    printf '%d check(s) failed\n' "$failures" >&2
    exit 1
fi
report ok "all checks passed"
