#!/bin/sh
# check_credential_hygiene.sh - fail on committed publish credentials or
# removed-platform (Bilibili/upos) code in the Z98 app tree.
#
# Scope: examples/z98 by default; TARGET=<dir> overrides it for focused tests.
# The committed plan/spec docs and examples/P5-*.txt are intentionally outside
# this scan. Test certificate/key fixtures are excluded because they are
# deliberate replay inputs, not app credentials.
#
# Patterns are case-sensitive except Bilibili. A case-insensitive WBI match
# would false-positive on wBitsPerSample, so WBI stays exact-case.
#
# Also rejects: missing cred.installCrashRedaction in examples/z98/z98irc, and
# std.io.print/printInt/write calls whose arguments name a credential (direct
# identifier or _password/_token suffix). String literals/help text are exempt,
# as is the IRC flood-token counter.
#
# Exit status: 0 when clean, 1 when any pattern matches.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT" || exit 2

TARGET="${TARGET:-examples/z98}"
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

# IRC must install crash redaction before credentials are loaded. This is a
# repo invariant, independent of the TARGET used for the focused scans above.
IRC_MAIN="examples/z98/z98irc/main.zig"
if [ -f "$IRC_MAIN" ] && grep -Fq 'installCrashRedaction' "$IRC_MAIN"; then
    echo "ok   - IRC installCrashRedaction"
else
    echo "FAIL: missing installCrashRedaction in $IRC_MAIN"
    fail=1
fi

# Reject obvious credential-to-log calls. Only direct identifiers in the
# call's argument list match; quoted help text is stripped first. The IRC
# flood-token counter is not a credential.
CRED_CALLS=$(grep -rIl --include='*.zig' $EXCLUDES \
    -E 'std\.io\.(print|printInt|write)[[:space:]]*\(' "$TARGET" 2>/dev/null \
    | while IFS= read -r f; do
        awk '
        function forbidden(id) {
            if (id == "flood_tokens" || id == "flood_token") return 0
            if (id == "password" || id == "passwd" || id == "secret") return 1
            if (id == "token" || id == "api_key" || id == "refresh_token") return 1
            if (id ~ /_password$/ || id ~ /_token$/) return 1
            return 0
        }
        {
            line = $0
            while (match(line, /std\.io\.(print|printInt|write)[[:space:]]*\(/)) {
                rest = substr(line, RSTART + RLENGTH)
                depth = 1
                i = 1
                args = ""
                while (i <= length(rest) && depth > 0) {
                    c = substr(rest, i, 1)
                    if (c == "(") depth++
                    else if (c == ")") {
                        depth--
                        if (depth == 0) break
                    }
                    args = args c
                    i++
                }
                gsub(/"[^"]*"/, "", args)
                n = split(args, parts, /[^A-Za-z0-9_]+/)
                bad = 0
                for (j = 1; j <= n; j++) {
                    if (forbidden(parts[j])) bad = 1
                }
                if (bad) print FILENAME ":" FNR ": " $0
                line = substr(rest, i + 1)
            }
        }' "$f"
    done)
if [ -n "$CRED_CALLS" ]; then
    echo "FAIL: credential-to-log calls"
    echo "$CRED_CALLS"
    fail=1
else
    echo "ok   - credential-to-log calls"
fi

if [ "$fail" -ne 0 ]; then
    echo "CREDENTIAL HYGIENE FAILED"
    exit 1
fi
echo "CREDENTIAL HYGIENE OK"
exit 0
