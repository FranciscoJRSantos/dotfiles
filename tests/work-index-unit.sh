#!/usr/bin/env bash
# Check the work-index user unit: it must run `work serve` as a background
# default.target service and survive a crash by restarting.
#
# File-only check: it never enables or starts the unit.
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
UNIT="$ROOT/systemd/.config/systemd/user/work-index.service"

failures=0
report() { printf '%-4s %s\n' "$1" "$2"; }
fail() { report FAIL "$1"; failures=$((failures + 1)); }
prop() { sed -n "s/^$1=//p" "$UNIT" | head -1; }

# The unit file itself must be well-formed. verify requires ExecStart to exist,
# so point %h at a throwaway home holding a stub `work`; that keeps the check
# independent of whether dotagents is stowed in the real home.
fakehome=$(mktemp -d)
trap 'rm -rf "$fakehome"' EXIT
mkdir -p "$fakehome/.agents/bin"
printf '#!/bin/sh\nexit 0\n' > "$fakehome/.agents/bin/work"
chmod +x "$fakehome/.agents/bin/work"
if HOME="$fakehome" systemd-analyze --user verify "$UNIT"; then
    report ok "unit file verifies"
else
    fail "unit file does not verify"
fi

# The server is installed in dotagents, not in this repo.
execstart=$(prop ExecStart)
if [ "$execstart" = "%h/.agents/bin/work serve" ]; then
    report ok "ExecStart=%h/.agents/bin/work serve"
else
    fail "ExecStart is '${execstart:-unset}', want %h/.agents/bin/work serve"
fi

# A crash must recover; stopping it stays final (so not Restart=always).
restart=$(prop Restart)
if [ "$restart" = "on-failure" ]; then
    report ok "Restart=on-failure"
else
    fail "Restart is '${restart:-unset}', want on-failure"
fi

restartsec=$(prop RestartSec)
if [ -n "$restartsec" ]; then
    report ok "RestartSec=$restartsec"
else
    fail "RestartSec is unset"
fi

# Without an explicit limit, systemd's default 5-in-10s gives up on a crash
# loop; 0 keeps retrying an unmonitored local server.
limit=$(prop StartLimitIntervalSec)
if [ "$limit" = "0" ]; then
    report ok "StartLimitIntervalSec=0"
else
    fail "StartLimitIntervalSec is '${limit:-unset}', want 0"
fi

# Background server, not tied to the Hyprland session.
wantedby=$(prop WantedBy)
if [ "$wantedby" = "default.target" ]; then
    report ok "WantedBy=default.target"
else
    fail "WantedBy is '${wantedby:-unset}', want default.target"
fi

# Output belongs in the user journal, like the other local servers.
for key in StandardOutput StandardError; do
    value=$(prop "$key")
    if [ "$value" = "journal" ]; then
        report ok "$key=journal"
    else
        fail "$key is '${value:-unset}', want journal"
    fi
done

if [ "$failures" -ne 0 ]; then
    printf '%d check(s) failed\n' "$failures" >&2
    exit 1
fi
report ok "all checks passed"
