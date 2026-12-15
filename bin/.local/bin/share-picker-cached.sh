#!/usr/bin/env bash
# Deduplicate xdg-desktop-portal-hyprland's share picker.
#
# Chromium-family apps (Chrome, Electron, Slack) open one ScreenCast session to
# build their own preview and another for the capture itself, and xdph runs its
# picker once per session. Upstream will not batch these (xdph#11, xdph#385), so
# one share shows several identical pickers. This wrapper runs the real picker
# once and replays that selection for any session that arrives within
# SHARE_PICKER_TTL seconds. Concurrent sessions are serialized, so the second
# one waits for the first picker instead of opening its own.
#
# Wire it up in ~/.config/hypr/xdph.conf:
#   screencopy {
#       custom_picker_binary = share-picker-cached.sh
#   }
#
# Environment:
#   SHARE_PICKER_TTL   seconds a selection is replayed (default 15)
#   SHARE_PICKER_BIN   picker to run (default: hyprland-share-picker on PATH)
#
# Cancelling is not cached: a picker that exits without a selection leaves the
# cache untouched so the next attempt can ask again.
set -euo pipefail
umask 077

TTL=${SHARE_PICKER_TTL:-15}
PICKER=${SHARE_PICKER_BIN:-hyprland-share-picker}
STATE=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/xdph-share-picker
CACHE=$STATE/selection
LOCK=$STATE/lock

mkdir -p "$STATE"

# Serialize concurrent sessions: while one picker is open the other waits here,
# then finds the first one's selection in the cache.
exec 9>"$LOCK"
flock -w 30 9 || true

if [[ -s $CACHE ]] && (( $(date +%s) - $(stat -c %Y "$CACHE") < TTL )); then
    cat "$CACHE"
    exit 0
fi

selection=$("$PICKER" "$@" || true)
if [[ $selection == *"[SELECTION]"* ]]; then
    printf '%s' "$selection" >"$CACHE"
    printf '%s' "$selection"
fi
