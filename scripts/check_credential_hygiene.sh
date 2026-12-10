#!/bin/sh
# check_credential_hygiene.sh - fail on committed publish credentials or
# removed-platform (Bilibili/upos) code in the Z98 app tree.
#
# Scope: examples/z98 only. The committed plan/spec docs and examples/P5-*.txt
# are intentionally outside this scan. Test certificate/key fixtures are
# excluded because they are deliberate replay inputs, not app credentials.
#
# Patterns are case-sensitive except Bilibili. A case-insensitive WBI match
# would false-positive on wBitsPerSample, so WBI stays exact-case.
#
# Exit status: 0 when clean, 1 when any pattern matches.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT" || exit 2

TARGET="examples/z98"
EXCLUDES="--exclude-dir=fixtures --exclude-dir=certs --exclude-dir=vectors"
EXCLUDES="$EXCLUDES --exclude=*.key --exclude=*.pem --exclude=*.bin"
EXCLUDES="$EXCLUDES --exclude=*.bmp --exclude=*.zip --exclude=*.tgz"
fail=0

# scan <label> <grep args...> : report matches under TARGET.
scan() {
    label=$1
    shift
    hits=$(grep -rIn $EXCLUDES "$@" "$TARGET" 2>/dev/null)
    if [ -n "$hits" ]; then
        echo "FAIL: $label"
        echo "$hits"
        fail=1
    else
        echo "ok   - $label"
    fi
}

scan "committed-secret patterns" -E \
    -e '-----BEGIN [A-Z ]*PRIVATE KEY-----' \
    -e 'AKIA[0-9A-Z]{16}' \
    -e 'aws_secret_access_key' \
    -e 'ghp_[A-Za-z0-9]{20,}' \
    -e 'xox[baprs]-[A-Za-z0-9-]{10,}' \
    -e 'sk_live_[A-Za-z0-9]{20,}' \
    -e 'AIza[0-9A-Za-z_-]{20,}' \
    -e 'client_secret=[A-Za-z0-9._-]{20,}'

scan "X-Upos-Auth" -F -e 'X-Upos-Auth'
scan "std_cookies" -F -e 'std_cookies'
scan "WBI" -F -e 'WBI'
scan "bili_jct" -F -e 'bili_jct'
scan "SESSDATA" -F -e 'SESSDATA'
scan "qrcode_key" -F -e 'qrcode_key'
scan "upos" -F -e 'upos'

# Bilibili is checked case-insensitively; the token cannot collide with
# wBitsPerSample, so the WBI false-positive rule does not apply here.
hits=$(grep -rIin $EXCLUDES -e 'bilibili' "$TARGET" 2>/dev/null)
if [ -n "$hits" ]; then
    echo "FAIL: Bilibili"
    echo "$hits"
    fail=1
else
    echo "ok   - Bilibili"
fi

if [ "$fail" -ne 0 ]; then
    echo "CREDENTIAL HYGIENE FAILED"
    exit 1
fi
echo "CREDENTIAL HYGIENE OK"
exit 0
