#!/bin/sh
# Insert the lid gate right before pam_fprintd in an authselect system-auth
# template. Idempotent. Usage: patch-system-auth.sh <system-auth template>
set -eu
file=$1

grep -q 'pam_exec.so quiet /usr/local/libexec/lid-open' "$file" && exit 0
grep -q '^auth .*pam_fprintd.so' "$file" || {
    echo "no pam_fprintd auth line in $file" >&2
    exit 1
}

# success -> fall through to pam_fprintd; closed/unreadable -> skip it (1 line).
sed -i '/^auth .*pam_fprintd\.so/i\
auth        [success=ignore default=1]                   pam_exec.so quiet /usr/local/libexec/lid-open {include if "with-fingerprint"}' "$file"
