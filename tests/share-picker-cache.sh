#!/usr/bin/env bash
# Tests for bin/.local/bin/share-picker-cached.sh.
# Dependency-free on purpose: bash + coreutils + util-linux, no bats.
# Run: bash tests/share-picker-cache.sh
set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
script=$repo/bin/.local/bin/share-picker-cached.sh
config=$repo/hyprland/.config/hypr/xdph.conf

if [[ ! -f $script ]]; then
    echo "FAIL $script is missing" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/stubs" "$work/cancel" "$work/out" "$work/run"

pass=0
fail=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
nok() {
    fail=$((fail + 1))
    printf 'FAIL %s\n' "$1"
    [[ $# -gt 1 ]] && printf '     %s\n' "$2"
}
assert_eq() { # name expected actual
    if [[ $2 == "$3" ]]; then ok "$1"; else nok "$1" "expected [$2] got [$3]"; fi
}
assert_contains() { # name needle haystack
    if [[ $3 == *"$2"* ]]; then ok "$1"; else nok "$1" "[$2] not in [$3]"; fi
}

stub() { # dir body
    printf '#!/usr/bin/env bash\n%s\n' "$2" >"$1/hyprland-share-picker"
    chmod +x "$1/hyprland-share-picker"
}

# shellcheck disable=SC2016 # stub bodies expand at run time, not now
stub "$work/stubs" 'printf "%s\n" "$*" >>"$OUT/calls"
sleep "${STUB_SLEEP:-0}"
printf "[SELECTION]/screen:HDMI-A-1\n"'
# shellcheck disable=SC2016
stub "$work/cancel" 'printf "%s\n" "$*" >>"$OUT/calls"'

# call stubbin [VAR=val...] -- args... ; prints the wrapper's stdout
call() {
    local stubbin=$1
    shift
    local envs=()
    while [[ $1 != -- ]]; do envs+=("$1"); shift; done
    shift
    (
        export OUT=$work/out XDG_RUNTIME_DIR=$work/run
        export PATH=$stubbin:$PATH
        env "${envs[@]}" "$script" "$@"
    ) 2>>"$work/out/stderr"
}

calls() { wc -l <"$work/out/calls" 2>/dev/null || echo 0; }
reset() { rm -rf "$work/out"/* "$work/run"/*; }

# --- one picker per share --------------------------------------------------

out=$(call "$work/stubs" --)
assert_eq "first session runs the picker" '[SELECTION]/screen:HDMI-A-1' "$out"
assert_eq "first session invoked the picker once" '1' "$(calls)"

out=$(call "$work/stubs" --)
assert_eq "follow-up session replays the selection" '[SELECTION]/screen:HDMI-A-1' "$out"
assert_eq "follow-up session did not open a picker" '1' "$(calls)"

out=$(call "$work/stubs" -- --allow-token)
assert_contains "follow-up session still replays with --allow-token" '[SELECTION]' "$out"

# --- expiry ----------------------------------------------------------------

reset
call "$work/stubs" SHARE_PICKER_TTL=0 -- >/dev/null
call "$work/stubs" SHARE_PICKER_TTL=0 -- >/dev/null
assert_eq "an expired selection opens the picker again" '2' "$(calls)"

# --- cancel ----------------------------------------------------------------

reset
out=$(call "$work/cancel" --)
assert_eq "a cancelled picker prints no selection" '' "$out"
out=$(call "$work/stubs" --)
assert_eq "a cancel is not cached, so the next attempt prompts" '2' "$(calls)"

# --- concurrency -----------------------------------------------------------

reset
call "$work/stubs" STUB_SLEEP=1 -- >"$work/out/a" &
first=$!
call "$work/stubs" STUB_SLEEP=1 -- >"$work/out/b" &
second=$!
wait "$first" "$second"
assert_eq "concurrent sessions share one picker" '1' "$(calls)"
assert_eq "concurrent session A gets the selection" '[SELECTION]/screen:HDMI-A-1' "$(cat "$work/out/a")"
assert_eq "concurrent session B gets the selection" '[SELECTION]/screen:HDMI-A-1' "$(cat "$work/out/b")"

# --- wiring ----------------------------------------------------------------

if [[ -f $config ]]; then
    ok "xdph.conf is tracked"
else
    nok "xdph.conf is tracked" "$config is missing"
fi
assert_contains "xdph.conf points at the wrapper" "custom_picker_binary = $HOME/.local/bin/share-picker-cached.sh" \
    "$(cat "$config" 2>/dev/null)"

# --- summary ---------------------------------------------------------------

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]
