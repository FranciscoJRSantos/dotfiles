#!/usr/bin/env bash
# Validate the tracked Hyprland config without touching the running session.
#
# Hyprland needs a private runtime dir or it cannot bind its IPC socket and
# never evaluates the config at all. The second check proves the chunk runs to
# its end: the generated hyprmoncfg monitor rules are loaded last, so a call
# that throws before them silently skips the whole applied layout while the rest
# of the config looks fine.
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
CONFIG="$ROOT/hyprland/.config/hypr/hyprland.lua"
COPY=""

failures=0
report() { printf '%-4s %s\n' "$1" "$2"; }
fail() { report FAIL "$1"; failures=$((failures + 1)); }

cleanup() { [ -z "$COPY" ] || rm -f "$COPY"; }
trap cleanup EXIT

validate() { # <config file>
    local runtime rc
    runtime=$(mktemp -d) || return 1
    chmod 700 "$runtime"
    env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY \
        XDG_RUNTIME_DIR="$runtime" Hyprland --verify-config -c "$1" 2>&1
    rc=$?
    rm -rf "$runtime"
    return "$rc"
}

# 2. Noctalia's hyprland template hook appends its own unguarded include unless
#    the file contains the literal marker, so the guarded call has to keep it -
#    and nothing may add an unguarded copy back.
marker_count=$(grep -cF 'require("noctalia")' "$CONFIG")
if [ "$marker_count" -ge 1 ]; then
    report ok "the Noctalia include marker is present, so its hook will not append"
else
    fail 'missing require("noctalia"); Noctalia will append an unguarded copy'
fi
unguarded=$(grep -cF 'require("noctalia").apply_theme()' "$CONFIG")
if [ "$unguarded" -eq 0 ]; then
    report ok "no unguarded Noctalia include"
else
    fail "an unguarded require(\"noctalia\").apply_theme() line is present"
fi

# 3. The tracked config parses cleanly.
if out=$(validate "$CONFIG"); then
    if printf '%s\n' "$out" | grep -qx 'config ok'; then
        report ok "hyprland.lua validates"
    else
        fail "hyprland.lua parsed without reaching the end (no 'config ok')"
    fi
else
    fail "hyprland.lua does not validate: $(printf '%s\n' "$out" | tail -n 2 | tr '\n' ' ')"
fi

# 2. Evaluation reaches the last statement of the file, where the generated
#    monitor profile is loaded. The copy keeps the same directory so Lua module
#    lookup behaves exactly as it does for the real config, and a stub module
#    next to it stands in for one Noctalia generated.
COPY="$(dirname "$CONFIG")/.chunk-end-$$.lua"
STUB="$(dirname "$CONFIG")/noctalia.lua"
if [ -e "$STUB" ]; then
    fail "$STUB already exists; remove it before running this test"
else
    cp "$CONFIG" "$COPY"
    cat > "$STUB" <<'LUA'
return { apply_theme = function() io.stderr:write("THEME_APPLIED\n") end }
LUA
    printf '\nio.stderr:write("CHUNK_END_REACHED\\n")\n' >> "$COPY"
    if out=$(validate "$COPY"); then
        if printf '%s\n' "$out" | grep -q 'CHUNK_END_REACHED'; then
            report ok "config chunk reaches the generated monitor profile load"
        else
            fail "config chunk aborted before the monitor profile load"
        fi
        if printf '%s\n' "$out" | grep -q 'THEME_APPLIED'; then
            report ok "the optional theme module is applied when present"
        else
            fail "the theme module was not applied although it exists"
        fi
    else
        fail "config copy does not validate: $(printf '%s\n' "$out" | tail -n 2 | tr '\n' ' ')"
    fi
fi
rm -f "$COPY" "$STUB"
COPY=""

if [ "$failures" -ne 0 ]; then
    printf '%d check(s) failed\n' "$failures" >&2
    exit 1
fi
report ok "all checks passed"
