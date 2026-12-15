#!/usr/bin/env bash
# Tests for host/fingerprint-lid: the lid check and the system-auth patch.
# Dependency-free on purpose: bash + coreutils. Never touches /etc.
# Run: bash tests/fingerprint-lid.sh
set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
dir=$repo/host/fingerprint-lid
lid=$dir/lid-open
patch=$dir/patch-system-auth.sh
template=/usr/share/authselect/default/local/system-auth

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

pass=0
fail=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
nok() {
    fail=$((fail + 1))
    printf 'FAIL %s\n' "$1"
    [[ $# -gt 1 ]] && printf '     %s\n' "$2"
}

# fake_lid <name> <state>...: one LID directory per state, ACPI format.
fake_lid() {
    local root=$work/$1 i=0
    shift
    mkdir -p "$root"
    for s in "$@"; do
        mkdir -p "$root/LID$i"
        printf 'state:      %s\n' "$s" >"$root/LID$i/state"
        i=$((i + 1))
    done
    printf '%s' "$root"
}

expect_exit() { # <want> <label> <cmd...>
    local want=$1 label=$2 got
    shift 2
    "$@" >/dev/null 2>&1
    got=$?
    if [[ $got == "$want" ]]; then ok "$label"; else nok "$label" "exit $got, want $want"; fi
}

expect_exit 0 "lid open -> run fingerprint" sh "$lid" "$(fake_lid open open)"
expect_exit 1 "lid closed -> skip fingerprint" sh "$lid" "$(fake_lid closed closed)"
expect_exit 1 "any lid closed -> skip fingerprint" sh "$lid" "$(fake_lid mixed open closed)"
expect_exit 0 "no lid -> run fingerprint" sh "$lid" "$(fake_lid none)"
mkdir -p "$work/garbage/LID0" && : >"$work/garbage/LID0/state"
expect_exit 1 "unreadable state -> skip fingerprint" sh "$lid" "$work/garbage"
real=$(sh "$lid"; echo $?)
if [[ $real == 0 || $real == 1 ]]; then ok "real /proc lid reads (exit $real)"; else nok "real /proc lid reads" "exit $real"; fi

if [[ -r $template ]]; then
    cp "$template" "$work/system-auth"
    sh "$patch" "$work/system-auth"
    sh "$patch" "$work/system-auth" # idempotent
    n=$(grep -c 'pam_exec.so quiet /usr/local/libexec/lid-open' "$work/system-auth")
    if [[ $n == 1 ]]; then ok "patch adds the lid check once"; else nok "patch adds the lid check once" "found $n"; fi
    before=$(grep -B1 'pam_fprintd.so' "$work/system-auth" | head -1)
    if [[ $before == *'[success=ignore default=1]'*'lid-open'*'{include if "with-fingerprint"}' ]]; then
        ok "lid check sits right before pam_fprintd, same feature guard"
    else
        nok "lid check sits right before pam_fprintd" "$before"
    fi
    if diff <(grep -v lid-open "$work/system-auth") "$template" >/dev/null; then
        ok "patch changes nothing else"
    else
        nok "patch changes nothing else"
    fi
else
    echo "skip patch tests: $template missing"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]
