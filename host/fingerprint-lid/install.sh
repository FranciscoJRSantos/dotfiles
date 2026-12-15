#!/bin/sh
# Skip the fingerprint prompt in sudo/polkit/greetd when the lid is closed.
# Installs the lid gate and switches authselect to custom/lid-fingerprint, a
# copy of "local" with the gate before pam_fprintd, keeping the current features.
# Run as root: sudo sh host/fingerprint-lid/install.sh
# Undo: sudo authselect select local <features> (see `authselect current`).
set -eu

here=$(dirname "$(readlink -f "$0")")
profile=lid-fingerprint

[ "$(id -u)" -eq 0 ] || {
    echo "run as root" >&2
    exit 1
}

install -D -o root -g root -m 0755 "$here/lid-open" /usr/local/libexec/lid-open
command -v restorecon >/dev/null && restorecon -F /usr/local/libexec/lid-open

current=$(authselect current --raw)
features=${current#* }
[ "$features" = "$current" ] && features=""

if [ ! -d "/etc/authselect/custom/$profile" ]; then
    authselect create-profile "$profile" -b local \
        --symlink-meta --symlink-nsswitch --symlink-dconf
fi
sh "$here/patch-system-auth.sh" "/etc/authselect/custom/$profile/system-auth"

# shellcheck disable=SC2086 # features is a word list on purpose
authselect select "custom/$profile" $features
authselect current
grep -n -B1 'pam_fprintd' /etc/pam.d/system-auth
