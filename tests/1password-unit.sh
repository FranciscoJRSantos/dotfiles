#!/usr/bin/env bash
# Check the 1Password user unit: what it declares, and that the restart limits
# it declares actually stop a failing service instead of looping.
#
# The storm test runs a throwaway transient unit with the values read out of the
# tracked file, so it never touches the real 1password.service.
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
UNIT="$ROOT/systemd/.config/systemd/user/1password.service"
UNIT_NAME="1password-restart-storm-test-$$"
TIMEOUT=45

failures=0
report() { printf '%-4s %s\n' "$1" "$2"; }
fail() { report FAIL "$1"; failures=$((failures + 1)); }
prop() { sed -n "s/^$1=//p" "$UNIT" | head -1; }

cleanup() {
    systemctl --user stop "$UNIT_NAME.service" >/dev/null 2>&1
    systemctl --user reset-failed "$UNIT_NAME.service" >/dev/null 2>&1
}
trap cleanup EXIT

# The unit file itself must be well-formed.
if systemd-analyze --user verify "$UNIT"; then
    report ok "unit file verifies"
else
    fail "unit file does not verify"
fi

# The executable condition guards against the RPM replacing the binary mid-upgrade.
condition=$(prop ConditionPathExists)
if [ "$condition" = "/usr/bin/1password" ]; then
    if [ -x "$condition" ]; then
        report ok "ConditionPathExists points at the installed binary"
    else
        fail "ConditionPathExists=$condition is not executable on this machine"
    fi
else
    fail "ConditionPathExists is '${condition:-unset}', want /usr/bin/1password"
fi

# Crash recovery must stay on; quitting from the tray must stay final.
restart=$(prop Restart)
if [ "$restart" = "on-failure" ]; then
    report ok "Restart=on-failure"
else
    fail "Restart is '${restart:-unset}', want on-failure"
fi

# The delay is what the storm test reproduces; pin it so dropping it reports here.
restartsec=$(prop RestartSec)
if [ "$restartsec" = "3" ]; then
    report ok "RestartSec=3"
else
    fail "RestartSec is '${restartsec:-unset}', want 3"
fi

# The limits must be explicit, or the 3s RestartSec outruns them.
interval=$(prop StartLimitIntervalSec)
burst=$(prop StartLimitBurst)
if [ -n "$interval" ] && [ -n "$burst" ]; then
    report ok "start limit declared: $burst starts per ${interval}s"
else
    fail "start limit not declared (StartLimitIntervalSec='${interval:-unset}' StartLimitBurst='${burst:-unset}')"
fi

if [ -z "$interval" ] || [ -z "$burst" ]; then
    # Nothing to reproduce without the limits; stop here.
    printf '%d check(s) failed\n' "$failures" >&2
    exit 1
fi

# Same restart policy on a service that always fails: it must give up.
if ! systemd-run --user --unit="$UNIT_NAME" --service-type=exec \
        --property=Restart="$restart" \
        --property=RestartSec="$(prop RestartSec)" \
        --property=StartLimitIntervalSec="$interval" \
        --property=StartLimitBurst="$burst" \
        /bin/false >/dev/null 2>&1; then
    fail "could not start the throwaway unit"
else
    deadline=$((SECONDS + TIMEOUT))
    state=""
    while [ "$SECONDS" -lt "$deadline" ]; do
        state=$(systemctl --user show "$UNIT_NAME.service" -p ActiveState --value 2>/dev/null)
        [ "$state" = "failed" ] || [ "$state" = "inactive" ] && break
        sleep 1
    done
    restarts=$(systemctl --user show "$UNIT_NAME.service" -p NRestarts --value 2>/dev/null)
    if [ "$state" = "failed" ] && [ "${restarts:-0}" -ge "$burst" ]; then
        report ok "a failing service stops after $restarts restarts"
    else
        fail "failing service ended '$state' with NRestarts=${restarts:-0}, want failed after $burst"
    fi
fi

if [ "$failures" -ne 0 ]; then
    printf '%d check(s) failed\n' "$failures" >&2
    exit 1
fi
report ok "all checks passed"
