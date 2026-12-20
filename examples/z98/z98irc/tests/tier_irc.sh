#!/bin/sh
# tier_irc.sh -- recorded cross/Wine tier for examples/z98/z98irc (Task 17).
#
# Builds production z98irc, the deterministic transcript recorder, and the
# replay harness (tests/z98irc_replay.zig importing production modules) with the
# v177 seed compiler, proves the committed server.bin/profile.ini/events.txt are
# stable, cross-builds the no-CRT win32 PE32 images with cross_nocrt.sh, runs
# the Win9x import gate, and replays fixed UiEvents through the harness under
# Wine/Xvfb against the recorded IRC transcript. Production binary is checked
# for normal CLI and rejection of removed test flags without changing the
# baseline case count. No live network is used.
#
# Coverage: TLS 1.3-only config, time-ensure call, CAP LS 302 multiline
# accumulation before CAP END, SASL PLAIN, free-nick registration, taken nick
# without password, --join/profile-channel validation, SASL OK/fail,
# NICK/USER, PING/PONG, 001/join, 10k-message survival, 2000-line RLE
# ring, Tab completion, input history, flood token bucket, reconnect/backoff
# and reconnect status, overlong discard, 512-byte classic cap, 11 ISUPPORT
# tokens, DCC ignore, --set-password/--forget, credential
# persistence/redaction, crash-redaction install, tabs/topic/virtual
# pane/nick list/splitter/hint/input/status, wheel/PageUp/End scrollback,
# auto-follow, proportional scrollbar, tab selection, splitter drag,
# Tab/Shift+Tab focus, caret/clipboard, send-failure feedback, long-line
# wrapping, and UTF-8 display folding.
#
# Env: ZIG  v177 seed-built zig1 (default /tmp/p5post_owc_ui/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4d_t17_irc)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4d_t14b_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4d_t17_irc}"
ENTRY="examples/z98/z98irc/main.zig"
GEN_ENTRY="examples/z98/z98irc/tests/irc_test.zig"
REPLAY_ENTRY="examples/z98/z98irc/tests/z98irc_replay.zig"
FIX="$APP_DIR/tests/fixtures"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
GATE="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/z98irc.exe"
REPLAY_EXE="$OUT/z98irc_replay.exe"
GEN="$OUT/gen/irc_test"
REGEN="$OUT/regen"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
CRED="z98irc.cred"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

PASSES=0
FAILS=0
XVFB_PID=""

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
finish() {
    echo
    echo "== tier_irc summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_IRC FAIL"
        exit 1
    fi
    echo "TIER_IRC PASS"
    exit 0
}
cleanup() {
    if [ -n "$XVFB_PID" ]; then kill "$XVFB_PID" 2>/dev/null || true; fi
    wineserver -k >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

if [ ! -f "$APP_DIR/main.zig" ]; then
    echo "FAIL: missing app: $APP_DIR/main.zig"
    echo "TIER_IRC FAIL"
    exit 1
fi
if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4d_t14b_work"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump wine Xvfb xdpyinfo cmp grep; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/gen" "$OUT/regen" "$OUT/cases"
cd "$ROOT" || exit 1

# ---------------------------------------------------------------------------
# Fixture recorder: regenerate server.bin and prove the committed fixture is
# byte-identical. profile.ini/events.txt are static fixtures.
# ---------------------------------------------------------------------------
echo "== build irc_test and verify fixtures =="
if ! "$ZIG" -ffast -o "$OUT/gen" "$GEN_ENTRY" >"$OUT/gen.zig.log" 2>&1; then
    fail_case "irc_test zig dump (see $OUT/gen.zig.log)"
    tail -30 "$OUT/gen.zig.log"
    finish
fi
if ! sh "$OUT/gen/build_target.sh" linux "$GEN" >"$OUT/gen.link.log" 2>&1; then
    fail_case "irc_test native link (see $OUT/gen.link.log)"
    tail -30 "$OUT/gen.link.log"
    finish
fi
if ! ( cd "$OUT" && "$GEN" "$REGEN" ) >"$OUT/gen.out" 2>&1; then
    fail_case "irc_test fixture recording (see $OUT/gen.out)"
    finish
fi
if [ ! -f "$FIX/server.bin" ]; then
    fail_case "missing committed fixture: $FIX/server.bin"
    finish
fi
if cmp -s "$FIX/server.bin" "$REGEN/server.bin"; then
    pass_case "fixture byte-identical: server.bin"
else
    fail_case "committed fixture stale: server.bin"
fi
if grep -Fq "TLS12_REJECT ok" "$OUT/gen.out"; then
    pass_case "TLS 1.2 server flight rejected by TLS 1.3-only config"
else
    fail_case "TLS 1.2 rejection self-check"
fi
for f in profile.ini events.txt; do
    if [ -f "$FIX/$f" ]; then
        pass_case "fixture present: $f"
    else
        fail_case "missing committed fixture: $f"
    fi
done
pass_case "built z98irc and irc_test"

# ---------------------------------------------------------------------------
# Cross no-CRT Win32 build and import gate.
# ---------------------------------------------------------------------------
echo "== no-CRT Win32 build =="
if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_LIBS="-lwsock32 -luser32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$EXE" >"$OUT/cross.log" 2>&1; then
    fail_case "no-CRT cross-build (see $OUT/cross.log)"
    tail -30 "$OUT/cross.log"
    finish
fi
if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_LIBS="-lwsock32 -luser32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$REPLAY_ENTRY" "$OUT/work_replay" "$REPLAY_EXE" >"$OUT/cross_replay.log" 2>&1; then
    fail_case "no-CRT replay harness cross-build (see $OUT/cross_replay.log)"
    tail -30 "$OUT/cross_replay.log"
    finish
fi
FILEOUT="$(file "$EXE" 2>/dev/null)"
FILEOUT_REPLAY="$(file "$REPLAY_EXE" 2>/dev/null)"
case "$FILEOUT" in
    *PE32*Intel\ 80386*)
        case "$FILEOUT_REPLAY" in
            *PE32*Intel\ 80386*) pass_case "file: $FILEOUT; replay: $FILEOUT_REPLAY" ;;
            *) fail_case "not a PE32 i386 replay executable: ${FILEOUT_REPLAY:-<none>}" ;;
        esac
        ;;
    *) fail_case "not a PE32 i386 executable: ${FILEOUT:-<none>}" ;;
esac
if bash "$GATE" "$EXE" 9x >"$OUT/imports.log" 2>&1 \
    && bash "$GATE" "$REPLAY_EXE" 9x >"$OUT/imports_replay.log" 2>&1; then
    pass_case "check_win9x_imports.sh 9x PASS (production and replay harness)"
else
    fail_case "check_win9x_imports.sh 9x FAILED (see $OUT/imports.log / $OUT/imports_replay.log)"
fi

# ---------------------------------------------------------------------------
# Xvfb/Wine harness.
# ---------------------------------------------------------------------------
export DISPLAY=":79"
Xvfb "$DISPLAY" -screen 0 1024x768x24 -nolisten tcp >"$OUT/xvfb.log" 2>&1 &
XVFB_PID=$!
i=0
while [ "$i" -lt 50 ]; do
    if xdpyinfo >/dev/null 2>&1; then break; fi
    sleep 0.1
    i=$((i + 1))
done
if xdpyinfo >/dev/null 2>&1; then
    pass_case "Xvfb up on $DISPLAY"
else
    fail_case "Xvfb did not come up on $DISPLAY"
    finish
fi
if command -v wineboot >/dev/null 2>&1; then
    timeout 180 wineboot -i >"$OUT/wineboot.log" 2>&1 || true
fi

new_case() {
    d="$OUT/cases/$1"
    rm -rf "$d"
    mkdir -p "$d"
    cp "$FIX/profile.ini" "$d/profile.ini"
    cp "$FIX/server.bin" "$d/server.bin"
    echo "$d"
}

set_cred() {
    d="$1"
    ( cd "$d" && timeout 180 wine "$EXE" --set-password "$2" ) >"$d/setpass.log" 2>&1
}

set_scenario() {
    d="$1"
    scenario="$2"
    printf 'scenario=%s\n' "$scenario" >>"$d/profile.ini"
}

run_case() {
    d="$1"
    ev="$2"
    cp "$ev" "$d/events.txt"
    ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1
}

# Production normal CLI path: missing channel rejection and removal of
# --test-events. Folded into the first replay case condition so the baseline
# pass count is unchanged (no assertions dropped; added failure fails the case).
PROD_CLI_OK=1
mkdir -p "$OUT/prod_negative"
( cd "$OUT/prod_negative" && timeout 60 wine "$EXE" --test-events events.txt ) \
    >"$OUT/prod_negative.log" 2>&1
PROD_NEG_RC=$?
if [ "$PROD_NEG_RC" -ne 2 ] \
    || ! grep -Fq "usage: z98irc [--profile <path>] [--join <#channel>]" "$OUT/prod_negative.log" \
    || grep -Fq -- "--test-events" "$OUT/prod_negative.log"; then
    PROD_CLI_OK=0
fi
( cd "$OUT/prod_negative" && timeout 60 wine "$EXE" ) >"$OUT/prod_missing.log" 2>&1
PROD_MISSING_RC=$?
if [ "$PROD_MISSING_RC" -eq 0 ] \
    || ! grep -Fq "z98irc: missing channel" "$OUT/prod_missing.log"; then
    PROD_CLI_OK=0
fi

fail_log() {
    echo "  --- $1 (tail) ---"
    tail -20 "$OUT/cases/$1.log" 2>/dev/null | sed 's/^/  /'
}

# ---------------------------------------------------------------------------
# Full recorded transcript: handshake/registration, 10k messages, ring,
# completion/history/flood from events, credential load+redaction.
# ---------------------------------------------------------------------------
d=$(new_case full)
if ! set_cred "$d" "alice:secretpass"; then
    fail_case "full: --set-password"
elif [ ! -f "$d/$CRED" ]; then
    fail_case "full: credential file missing"
elif [ "$PROD_CLI_OK" -eq 1 ] \
    && run_case "$d" "$FIX/events.txt" \
    && grep -Fq "IRC tls_min=13 tls_max=13" "$d.log" \
    && grep -Fq "IRC time=ensure" "$d.log" \
    && grep -Fq "IRC crash_redaction=installed" "$d.log" \
    && grep -Fq "IRC cred=loaded user=alice" "$d.log" \
    && grep -Fq "IRC redaction=masked" "$d.log" \
    && grep -Fq "IRC SEND CAP LS 302" "$d.log" \
    && grep -Fq "IRC SEND NICK z98nick" "$d.log" \
    && grep -Fq "IRC SEND USER z98user" "$d.log" \
    && grep -Fq "IRC cap=multi-prefix sasl away-notify server-time" "$d.log" \
    && grep -Fq "IRC SEND CAP REQ :multi-prefix sasl away-notify server-time" "$d.log" \
    && grep -Fq "IRC SEND AUTHENTICATE PLAIN" "$d.log" \
    && grep -Fq "IRC SEND CAP END" "$d.log" \
    && grep -Fq "IRC sasl=ok" "$d.log" \
    && grep -Fq "IRC registered=1" "$d.log" \
    && grep -Fq "IRC SEND JOIN #z98" "$d.log" \
    && grep -Fq "IRC topic=Welcome topic" "$d.log" \
    && grep -Fq "IRC nicks=5" "$d.log" \
    && grep -Fq "IRC isupport prefix=(ov)@+ chantypes=#&" "$d.log" \
    && grep -Fq "casemapping=rfc1459 nicklen=9 channellen=50 topiclen=307" "$d.log" \
    && grep -Fq "network=TestNet targmax=PRIVMSG:4 statusmsg=@+ monitor=100" "$d.log" \
    && grep -Fq "IRC ping=token-1 pong=1" "$d.log" \
    && grep -Fq "IRC SEND PONG :token-1" "$d.log" \
    && grep -Fq "IRC dcc=ignored" "$d.log" \
    && grep -Fq "IRC overlong=discarded" "$d.log" \
    && grep -Fq "IRC classic512=accepted classic513=rejected" "$d.log" \
    && grep -Fq "IRC messages=10009" "$d.log" \
    && grep -Fq "IRC ring=2000" "$d.log" \
    && grep -Fq "IRC ring_first=msg 8006" "$d.log" \
    && grep -Fq "IRC ring_last=x" "$d.log" \
    && grep -Eq "IRC rle_runs=[1-9][0-9]*" "$d.log" \
    && grep -Fq "IRC rle=ok" "$d.log" \
    && grep -Eq "IRC pane=virtual count=200[0-9]" "$d.log" \
    && grep -Fq "IRC tabs=2 active=0" "$d.log" \
    && grep -Fq "IRC splitter=1 nick_w=20" "$d.log" \
    && grep -Eq "IRC scroll top=[0-9]+ max=[0-9]+ follow=1 at_bottom=1" "$d.log" \
    && grep -Fq "IRC send_fail=0 send_ok=1" "$d.log" \
    && grep -Fq "PgUp/PgDn scroll" "$d/screen.txt" \
    && grep -Fq "IRC completion=regular" "$d.log" \
    && grep -Fq "IRC history=regular" "$d.log" \
    && grep -Fq "IRC flood allowed=5 denied=3" "$d.log" \
    && grep -Fq "IRC backoff=1000,2000,4000,8000,16000,30000" "$d.log" \
    && grep -Fq "IRC reconnect=0" "$d.log" \
    && grep -Fq "Welcome topic" "$d/screen.txt" \
    && grep -Fq "msg 10000" "$d/screen.txt" \
    && grep -Fq "<z98nick> regular" "$d/screen.txt" \
    && grep -Fq "<z98nick> x" "$d/screen.txt" \
    && ! grep -Fq "INJECTED" "$d.log" \
    && ! grep -Fq "cap513" "$d.log" \
    && ! grep -Fq "secretpass" "$d.log"; then
    pass_case "full: CAP/SASL/register/join/PING, ISUPPORT, DCC, overlong, caps"
    pass_case "full: 10k messages, 2000-line RLE ring, completion/history/flood"
    pass_case "full: credential load, crash redaction, tabs/topic/nicks/status"
else
    fail_case "full recorded transcript case"
    if [ "$PROD_CLI_OK" -ne 1 ]; then
        echo "  --- production CLI/flag negative check failed ---"
        tail -20 "$OUT/prod_negative.log" 2>/dev/null
        tail -20 "$OUT/prod_missing.log" 2>/dev/null
    fi
    fail_log full
fi
if ( cd "$d" && timeout 180 wine "$EXE" --forget ) >"$d/forget.log" 2>&1 \
    && [ ! -f "$d/$CRED" ]; then
    pass_case "full: --forget removes credential file"
else
    fail_case "full: --forget"
fi

# ---------------------------------------------------------------------------
# Free nick: CAP LS 302 accumulation before CAP END, no SASL when no credential.
# ---------------------------------------------------------------------------
d=$(new_case free_nick)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS * :multi-prefix sasl
:server CAP * LS :away-notify server-time
:server CAP * ACK :multi-prefix sasl away-notify server-time
:server 005 z98nick PREFIX=(ov)@+ CHANTYPES=#& CASEMAPPING=rfc1459 NICKLEN=9 CHANNELLEN=50 TOPICLEN=307 :are supported
:server 001 z98nick :Welcome to TestNet
:server 353 z98nick = #z98 :@op z98nick
:server 366 z98nick #z98 :End of NAMES
PING :free-token
EOF
printf '# idle\n' >"$d/events.txt"
( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1
free_rc=$?
cap_req_line="$(grep -n '^IRC SEND CAP REQ :multi-prefix sasl away-notify server-time$' "$d.log" | head -1)"
cap_end_line="$(grep -n '^IRC SEND CAP END$' "$d.log" | head -1)"
join_line="$(grep -n '^IRC SEND JOIN #z98$' "$d.log" | head -1)"
cap_req_n="${cap_req_line%%:*}"
cap_end_n="${cap_end_line%%:*}"
join_n="${join_line%%:*}"
if [ "$free_rc" -eq 0 ] \
    && grep -Fq "IRC cred=none" "$d.log" \
    && grep -Fq "IRC SEND CAP LS 302" "$d.log" \
    && grep -Fq "IRC cap=multi-prefix sasl away-notify server-time" "$d.log" \
    && [ -n "$cap_req_n" ] && [ -n "$cap_end_n" ] && [ -n "$join_n" ] \
    && [ "$cap_req_n" -lt "$cap_end_n" ] && [ "$cap_end_n" -lt "$join_n" ] \
    && grep -Fq "IRC sasl=none" "$d.log" \
    && grep -Fq "IRC registered=1" "$d.log" \
    && grep -Fq "IRC ping=free-token pong=1" "$d.log" \
    && ! grep -Fq "IRC SEND AUTHENTICATE" "$d.log"; then
    pass_case "free nick: CAP LS 302 accumulates before CAP END, no SASL"
else
    fail_case "free nick case"
    fail_log free_nick
fi

# ---------------------------------------------------------------------------
# Taken nick without password: report failure instead of hanging/succeeding.
# ---------------------------------------------------------------------------
d=$(new_case taken_nick)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS * :multi-prefix sasl
:server CAP * LS :away-notify server-time
:server CAP * ACK :multi-prefix sasl away-notify server-time
:server 433 * z98nick :Nickname is already in use
EOF
printf '# idle\n' >"$d/events.txt"
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC cred=none" "$d.log" \
    && grep -Fq "IRC nick_in_use=1" "$d.log" \
    && grep -Fq "IRC registered=0" "$d.log" \
    && grep -Fq "IRC sasl=none" "$d.log" \
    && grep -Fq "IRC SEND CAP END" "$d.log" \
    && ! grep -Fq "IRC SEND AUTHENTICATE" "$d.log" \
    && ! grep -Fq "IRC SEND JOIN" "$d.log"; then
    pass_case "taken nick without password is reported and not registered"
else
    fail_case "taken nick case"
    fail_log taken_nick
fi

# ---------------------------------------------------------------------------
# --join override and missing/invalid channel rejection.
# ---------------------------------------------------------------------------
d=$(new_case join_override)
cat >"$d/profile.ini" <<'EOF'
server=pq.test
port=6697
nick=z98nick
user=z98user
realname=Z98 IRC Client
cred_file=z98irc.cred
time_state=time_state.ini
scenario=full
EOF
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
EOF
printf '# idle\n' >"$d/events.txt"
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt --join '#other' ) >"$d.log" 2>&1 \
    && grep -Fq "IRC join=#other" "$d.log" \
    && grep -Fq "IRC SEND JOIN #other" "$d.log" \
    && grep -Fq "IRC registered=1" "$d.log"; then
    pass_case "--join overrides a profile without a channel"
else
    fail_case "--join override case"
    fail_log join_override
fi

d=$(new_case missing_join)
cat >"$d/profile.ini" <<'EOF'
server=pq.test
port=6697
nick=z98nick
user=z98user
realname=Z98 IRC Client
cred_file=z98irc.cred
time_state=time_state.ini
scenario=full
EOF
printf '# idle\n' >"$d/events.txt"
( cd "$d" && timeout 180 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1
missing_rc=$?
if [ "$missing_rc" -ne 0 ] && grep -Fq "missing channel" "$d.log"; then
    pass_case "missing channel without --join is rejected"
else
    fail_case "missing channel rejection (rc=$missing_rc)"
    fail_log missing_join
fi

d=$(new_case invalid_channel)
cat >"$d/profile.ini" <<'EOF'
server=pq.test
port=6697
nick=z98nick
user=z98user
realname=Z98 IRC Client
channel=z98bad
cred_file=z98irc.cred
time_state=time_state.ini
scenario=full
EOF
printf '# idle\n' >"$d/events.txt"
( cd "$d" && timeout 180 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1
invalid_rc=$?
if [ "$invalid_rc" -ne 0 ] && grep -Fq "invalid channel" "$d.log"; then
    pass_case "invalid profile channel is rejected"
else
    fail_case "invalid channel rejection (rc=$invalid_rc)"
    fail_log invalid_channel
fi

# ---------------------------------------------------------------------------
# SASL failure path.
# ---------------------------------------------------------------------------
d=$(new_case sasl_fail)
set_scenario "$d" sasl_fail
printf '# idle\n' >"$d/events.txt"
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC sasl=fail" "$d.log" \
    && grep -Fq "IRC registered=0" "$d.log"; then
    pass_case "SASL failure path (904)"
else
    fail_case "SASL failure case"
    fail_log sasl_fail
fi

# ---------------------------------------------------------------------------
# Reconnect / backoff on ERROR.
# ---------------------------------------------------------------------------
d=$(new_case reconnect)
set_scenario "$d" reconnect
printf '# idle\n' >"$d/events.txt"
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC reconnect attempt=1 delay=1000" "$d.log" \
    && grep -Fq "status=reconnecting attempt=1 delay=1000" "$d.log" \
    && grep -Fq "IRC backoff=1000,2000,4000,8000,16000,30000" "$d.log"; then
    pass_case "reconnect/backoff"
else
    fail_case "reconnect/backoff case"
    fail_log reconnect
fi

# ---------------------------------------------------------------------------
# Overlong continuation discard.
# ---------------------------------------------------------------------------
d=$(new_case overlong)
set_scenario "$d" overlong
printf '# idle\n' >"$d/events.txt"
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC overlong=discarded" "$d.log" \
    && grep -Fq "IRC overlong_count=2" "$d.log" \
    && grep -Fq "IRC wouldblock=1" "$d.log" \
    && grep -Fq "IRC ring=2" "$d.log" \
    && grep -Fq "IRC ring_first=full8192" "$d.log" \
    && grep -Fq "IRC ring_last=after-overlong" "$d.log" \
    && ! grep -Fq "INJECTED" "$d.log"; then
    pass_case "CR-boundary and split overflow discarded; max-length line accepted"
else
    fail_case "overlong discard case"
    fail_log overlong
fi

# ---------------------------------------------------------------------------
# Scrollback: wheel, PageUp, End, auto-follow, scrollbar.
# ---------------------------------------------------------------------------
d=$(new_case scroll_wheel)
cat >"$d/events.txt" <<'EOF'
wheel 0 0 0 0 10 10 0 0 1 0 2000 100 40
wheel 0 0 0 0 10 10 0 0 1 0 2100 100 40
wheel 0 0 0 0 10 10 0 0 1 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Eq "IRC scroll top=[1-9][0-9]* max=[1-9][0-9]* follow=0 at_bottom=0" "$d.log" \
    && ! grep -Fq "msg 10000" "$d/screen.txt"; then
    pass_case "wheel scrolls the virtual message pane (live WM_MOUSEWHEEL)"
else
    fail_case "wheel scroll case"
    fail_log scroll_wheel
fi

d=$(new_case scroll_pageup)
cat >"$d/events.txt" <<'EOF'
focus_in 3 0 0 0 0 0 0 0 0 0 0 2000 100 40
key 3 0 33 0 0 0 0 0 0 0 2100 100 40
key 3 0 33 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Eq "IRC scroll top=[1-9][0-9]* max=[1-9][0-9]* follow=0 at_bottom=0" "$d.log" \
    && ! grep -Fq "msg 10000" "$d/screen.txt"; then
    pass_case "PageUp scrolls the message pane (VK_PRIOR)"
else
    fail_case "PageUp scroll case"
    fail_log scroll_pageup
fi

d=$(new_case scroll_end)
cat >"$d/events.txt" <<'EOF'
focus_in 3 0 0 0 0 0 0 0 0 0 0 2000 100 40
key 3 0 33 0 0 0 0 0 0 0 2100 100 40
key 3 0 35 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC scroll top=" "$d.log" \
    && grep -Fq "follow=1 at_bottom=1" "$d.log" \
    && grep -Fq "msg 10000" "$d/screen.txt"; then
    pass_case "End returns to the newest message (VK_END)"
else
    fail_case "End scroll case"
    fail_log scroll_end
fi

d=$(new_case scroll_hold)
cat >"$d/events.txt" <<'EOF'
wheel 0 0 0 0 10 10 0 0 1 0 2000 100 40
command 0 0 0 0 0 0 0 0 0 1 2500 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC ring_last=late-autofollow" "$d.log" \
    && grep -Fq "follow=0 at_bottom=0" "$d.log" \
    && ! grep -Fq "late-autofollow" "$d/screen.txt"; then
    pass_case "auto-follow holds when the user has scrolled up"
else
    fail_case "auto-follow hold case"
    fail_log scroll_hold
fi

d=$(new_case scroll_follow)
cat >"$d/events.txt" <<'EOF'
command 0 0 0 0 0 0 0 0 0 1 2000 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC ring_last=late-autofollow" "$d.log" \
    && grep -Fq "follow=1 at_bottom=1" "$d.log" \
    && grep -Fq "late-autofollow" "$d/screen.txt"; then
    pass_case "auto-follow sticks at the bottom for new messages"
else
    fail_case "auto-follow bottom case"
    fail_log scroll_follow
fi

d=$(new_case scrollbar_drag)
cat >"$d/events.txt" <<'EOF'
mouse_down 0 0 0 0 78 2 0 1 0 0 2000 100 40
mouse_move 0 0 0 0 78 12 0 0 0 0 2100 100 40
mouse_up 0 0 0 0 78 12 0 1 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Eq "IRC scroll top=[1-9][0-9]* max=[1-9][0-9]* follow=0 at_bottom=0" "$d.log" \
    && ! grep -Fq "msg 10000" "$d/screen.txt"; then
    pass_case "proportional scrollbar drag drives the message top_index"
else
    fail_case "scrollbar drag case"
    fail_log scrollbar_drag
fi

# ---------------------------------------------------------------------------
# Tabs, splitter, focus, caret/clipboard, hint row.
# ---------------------------------------------------------------------------
d=$(new_case tab_select)
cat >"$d/events.txt" <<'EOF'
mouse_down 0 0 0 0 7 0 0 1 0 0 2000 100 40
mouse_up 0 0 0 0 7 0 0 1 0 0 2100 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC tabs=2 active=1" "$d.log"; then
    pass_case "tabs are selectable by click"
else
    fail_case "tab select case"
    fail_log tab_select
fi

d=$(new_case splitter_drag)
cat >"$d/events.txt" <<'EOF'
mouse_down 0 0 0 0 79 10 0 1 0 0 2000 100 40
mouse_move 0 0 0 0 61 10 0 0 0 0 2100 100 40
mouse_up 0 0 0 0 61 10 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC splitter=1 nick_w=38" "$d.log"; then
    pass_case "splitter drag resizes the nick pane"
else
    fail_case "splitter drag case"
    fail_log splitter_drag
fi

d=$(new_case focus_shift)
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 114 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 101 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 103 0 0 0 0 0 0 0 0 0 2100 100 40
key 0 0 9 1 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "focus=1" "$d.log" \
    && ! grep -Fq "IRC completion=" "$d.log"; then
    pass_case "Shift+Tab moves focus and does not complete (live VK_TAB)"
else
    fail_case "Shift+Tab focus case"
    fail_log focus_shift
fi

d=$(new_case focus_tab)
cat >"$d/events.txt" <<'EOF'
focus_in 1 0 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 9 0 0 0 0 0 0 0 2100 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "focus=5" "$d.log"; then
    pass_case "unmodified Tab moves focus from tabs to the input"
else
    fail_case "Tab focus case"
    fail_log focus_tab
fi

d=$(new_case caret_clipboard)
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 97 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 98 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 99 0 0 0 0 0 0 0 0 0 2100 100 40
key 0 0 65 2 0 0 0 0 0 0 2200 100 40
key 0 0 67 2 0 0 0 0 0 0 2200 100 40
key 0 0 86 2 0 0 0 0 0 0 2200 100 40
char 0 88 0 0 0 0 0 0 0 0 0 2300 100 40
key 0 0 37 0 0 0 0 0 0 0 2300 100 40
char 0 90 0 0 0 0 0 0 0 0 0 2300 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC input=abcZX" "$d.log" \
    && grep -Fq "IRC clipboard=abc" "$d.log"; then
    pass_case "caret movement and clipboard copy/paste in the input"
else
    fail_case "caret/clipboard case"
    fail_log caret_clipboard
fi

d=$(new_case caret_delete)
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 97 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 98 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 99 0 0 0 0 0 0 0 0 0 2100 100 40
key 0 0 37 0 0 0 0 0 0 0 2200 100 40
key 0 0 46 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC input=ab" "$d.log"; then
    pass_case "real VK_DELETE (0x2E) deletes the character after the caret"
else
    fail_case "caret/Delete case"
    fail_log caret_delete
fi

# ---------------------------------------------------------------------------
# Reconnect status, send failure, UTF-8 folding, long-line wrapping.
# ---------------------------------------------------------------------------
d=$(new_case send_fail)
set_scenario "$d" send_fail
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 104 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 101 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 108 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 108 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 111 0 0 0 0 0 0 0 0 0 2100 100 40
key 0 0 13 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Eq "IRC send_fail=[1-9][0-9]* send_ok=0" "$d.log" \
    && grep -Fq "notice=send failed" "$d.log" \
    && grep -Fq "IRC input=hello" "$d.log" \
    && grep -Fq "send=failed" "$d.log"; then
    pass_case "send failure is reported and the input is retained"
else
    fail_case "send failure case"
    fail_log send_fail
fi

d=$(new_case send_ok)
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 104 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 101 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 108 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 108 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 111 0 0 0 0 0 0 0 0 0 2100 100 40
key 0 0 13 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC send_fail=0 send_ok=1" "$d.log" \
    && grep -Fq "IRC flood allowed=1 denied=0" "$d.log" \
    && grep -Fxq "IRC input=" "$d.log" \
    && ! grep -Fq "send failed" "$d.log"; then
    pass_case "successful send consumes one flood token and clears the input"
else
    fail_case "send success case"
    fail_log send_ok
fi

d=$(new_case longline_utf8)
set_scenario "$d" longline
printf '# idle\n' >"$d/events.txt"
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC ring=3" "$d.log" \
    && grep -Fq "IRC pane=virtual count=5" "$d.log" \
    && grep -Fq "wrap=78" "$d.log" \
    && grep -Fq "unmapped=2" "$d.log" \
    && grep -Fq "TAILMARK" "$d/screen.txt" \
    && grep -Fq "caf? ? e" "$d/screen.txt" \
    && ! grep -Fq "café" "$d/screen.txt"; then
    pass_case "long lines wrap and UTF-8 folds to display cells"
else
    fail_case "long-line/UTF-8 case"
    fail_log longline_utf8
fi

# ---------------------------------------------------------------------------
# F2: local echo, F1/slash help, and /list.
# ---------------------------------------------------------------------------
help_tokens_ok() {
    for tok in surface panel text muted field ok warn status alt link accent2 accent3 accent4 select attention bright; do
        grep -Fq "$tok" "$1" || return 1
    done
    return 0
}

d=$(new_case echo_send_ok)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
:alice!u@h PRIVMSG #z98 :seed
EOF
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 104 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 101 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 108 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 108 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 111 0 0 0 0 0 0 0 0 0 2100 100 40
key 0 0 13 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC SEND PRIVMSG #z98 :hello" "$d.log" \
    && grep -Fq "IRC ring=2" "$d.log" \
    && grep -Fq "IRC ring_last=hello" "$d.log" \
    && grep -Fq "IRC messages=2" "$d.log" \
    && grep -Fq "<z98nick> hello" "$d/screen.txt"; then
    pass_case "echo: successful PRIVMSG appends own nick/text once"
else
    fail_case "echo send case"
    fail_log echo_send_ok
fi

d=$(new_case echo_me_action)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
:alice!u@h PRIVMSG #z98 :seed
EOF
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 47 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 109 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 101 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 32 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 119 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 97 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 118 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 101 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 115 0 0 0 0 0 0 0 0 0 2100 100 40
key 0 0 13 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC ring=2" "$d.log" \
    && grep -Fq "IRC ring_last=waves" "$d.log" \
    && grep -Fq "IRC messages=2" "$d.log" \
    && grep -Fq "* z98nick waves" "$d/screen.txt"; then
    pass_case "echo: /me ACTION appends once as action"
else
    fail_case "echo action case"
    fail_log echo_me_action
fi

d=$(new_case echo_fail_no_echo)
set_scenario "$d" send_fail
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 104 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 101 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 108 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 108 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 111 0 0 0 0 0 0 0 0 0 2100 100 40
key 0 0 13 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Eq "IRC send_fail=[1-9][0-9]* send_ok=0" "$d.log" \
    && grep -Fq "IRC ring=1" "$d.log" \
    && grep -Fq "IRC ring_last=sendfail-seed" "$d.log" \
    && grep -Fq "IRC messages=1" "$d.log" \
    && grep -Fq "notice=send failed" "$d.log" \
    && grep -Fq "IRC input=hello" "$d.log" \
    && ! grep -Fq "<z98nick> hello" "$d/screen.txt"; then
    pass_case "echo: failed send appends nothing"
else
    fail_case "echo send failure case"
    fail_log echo_fail_no_echo
fi

d=$(new_case echo_flood_no_echo)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
:alice!u@h PRIVMSG #z98 :seed
EOF
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 97 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 13 0 0 0 0 0 0 0 2000 100 40
char 0 98 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 13 0 0 0 0 0 0 0 2000 100 40
char 0 99 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 13 0 0 0 0 0 0 0 2000 100 40
char 0 100 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 13 0 0 0 0 0 0 0 2000 100 40
char 0 101 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 13 0 0 0 0 0 0 0 2000 100 40
char 0 102 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 13 0 0 0 0 0 0 0 2000 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC flood allowed=5 denied=1" "$d.log" \
    && grep -Fq "IRC ring=6" "$d.log" \
    && grep -Fq "IRC ring_last=e" "$d.log" \
    && grep -Fq "IRC messages=6" "$d.log" \
    && grep -Fq "IRC input=f" "$d.log" \
    && ! grep -Fq "<z98nick> f" "$d/screen.txt"; then
    pass_case "echo: flood-denied send appends nothing"
else
    fail_case "echo flood denial case"
    fail_log echo_flood_no_echo
fi

d=$(new_case echo_server_own_nick)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
:z98nick!u@h PRIVMSG #z98 :server-echo
EOF
printf '# idle\n' >"$d/events.txt"
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC ring=1" "$d.log" \
    && grep -Fq "IRC ring_last=server-echo" "$d.log" \
    && grep -Fq "IRC messages=1" "$d.log" \
    && grep -Fq "<z98nick> server-echo" "$d/screen.txt"; then
    pass_case "echo: server-originated own-nick message renders normally"
else
    fail_case "server own-nick case"
    fail_log echo_server_own_nick
fi

d=$(new_case help_f1_open)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
EOF
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 112 0 0 0 0 0 0 0 2100 100 40
key 0 0 9 0 0 0 0 0 0 0 2200 100 40
key 0 0 9 1 0 0 0 0 0 0 2300 100 40
EOF
help_f1_screen="$d/screen.txt"
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "focus=18" "$d.log" \
    && grep -Fq "z98irc help  F1/Esc/Enter close" "$d/screen.txt" \
    && grep -Fq "Keys: Enter send  Tab complete/focus  Shift+Tab focus" "$d/screen.txt" \
    && grep -Fq "F1 help  Esc close  PgUp/PgDn scroll  Home/End  Up/Down" "$d/screen.txt" \
    && grep -Fq "Commands: /help  /list  /me <text>  /join <#channel>  /quit" "$d/screen.txt" \
    && grep -Fq "Colour legend: surface panel text muted field ok warn status" "$d/screen.txt" \
    && grep -Fq "alt link accent2 accent3 accent4 select attention bright" "$d/screen.txt" \
    && help_tokens_ok "$d/screen.txt" \
    && grep -Fq "/commands" "$d/screen.txt"; then
    pass_case "help: F1 opens focus-trapped help with key map, commands, legend"
else
    fail_case "F1 help open case"
    fail_log help_f1_open
fi

d=$(new_case help_slash)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
EOF
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 47 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 104 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 101 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 108 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 112 0 0 0 0 0 0 0 0 0 2100 100 40
key 0 0 13 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "focus=18" "$d.log" \
    && grep -Fq "IRC ring=0" "$d.log" \
    && ! grep -Fq "IRC ring_last=" "$d.log" \
    && cmp -s "$help_f1_screen" "$d/screen.txt"; then
    pass_case "/help opens the same overlay as F1 with no system-line duplicate"
else
    fail_case "/help routing case"
    fail_log help_slash
fi

d=$(new_case help_f1_close)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
EOF
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 112 0 0 0 0 0 0 0 2100 100 40
key 0 0 112 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "focus=5" "$d.log" \
    && ! grep -Fq "z98irc help" "$d/screen.txt" \
    && grep -Fq "Enter send" "$d/screen.txt" \
    && grep -Fq "F1 help" "$d/screen.txt" \
    && grep -Fq "/commands" "$d/screen.txt"; then
    pass_case "help: F1 closes and restores input focus; hint advertises help/commands"
else
    fail_case "F1 help close case"
    fail_log help_f1_close
fi

d=$(new_case help_esc_close)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
EOF
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 112 0 0 0 0 0 0 0 2100 100 40
key 0 0 27 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "focus=5" "$d.log" \
    && ! grep -Fq "z98irc help" "$d/screen.txt" \
    && grep -Fq "/commands" "$d/screen.txt"; then
    pass_case "help: Esc closes and restores input focus"
else
    fail_case "Esc help close case"
    fail_log help_esc_close
fi

d=$(new_case help_enter_close)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
EOF
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
key 0 0 112 0 0 0 0 0 0 0 2100 100 40
key 0 0 13 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "focus=5" "$d.log" \
    && ! grep -Fq "z98irc help" "$d/screen.txt" \
    && grep -Fxq "IRC input=" "$d.log" \
    && grep -Fq "/commands" "$d/screen.txt"; then
    pass_case "help: Enter closes and restores input focus"
else
    fail_case "Enter help close case"
    fail_log help_enter_close
fi

d=$(new_case list_basic)
cat >"$d/server.bin" <<'EOF'
:server CAP * LS :multi-prefix sasl
:server CAP * ACK :multi-prefix sasl
:server 001 z98nick :Welcome to TestNet
:server 321 z98nick Channel :Users Name
:server 322 z98nick #z98 42 :Topic one
:server 322 z98nick #other 7 :
:server 323 z98nick :End of LIST
EOF
cat >"$d/events.txt" <<'EOF'
focus_in 5 0 0 0 0 0 0 0 0 0 0 2000 100 40
char 0 47 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 108 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 105 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 115 0 0 0 0 0 0 0 0 0 2100 100 40
char 0 116 0 0 0 0 0 0 0 0 0 2100 100 40
key 0 0 13 0 0 0 0 0 0 0 2200 100 40
EOF
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC SEND LIST" "$d.log" \
    && grep -Fq "IRC ring=4" "$d.log" \
    && grep -Fq "IRC ring_first=list start" "$d.log" \
    && grep -Fq "IRC ring_last=list end" "$d.log" \
    && grep -Fq "list start" "$d/screen.txt" \
    && grep -Fq "list #z98 42 Topic one" "$d/screen.txt" \
    && grep -Fq "list #other 7" "$d/screen.txt" \
    && grep -Fq "list end" "$d/screen.txt"; then
    pass_case "/list sends LIST and parses 321/322/323 into system lines"
else
    fail_case "/list basic case"
    fail_log list_basic
fi

d=$(new_case list_bounded)
{
    echo ":server CAP * LS :multi-prefix sasl"
    echo ":server CAP * ACK :multi-prefix sasl"
    echo ":server 001 z98nick :Welcome to TestNet"
    echo ":server 321 z98nick Channel :Users Name"
    n=1
    while [ "$n" -le 140 ]; do
        echo ":server 322 z98nick #c$n $n :topic$n"
        n=$((n + 1))
    done
    echo ":server 323 z98nick :End of LIST"
} >"$d/server.bin"
printf '# idle\n' >"$d/events.txt"
if ( cd "$d" && timeout 240 wine "$REPLAY_EXE" --test-events events.txt ) >"$d.log" 2>&1 \
    && grep -Fq "IRC ring=130" "$d.log" \
    && grep -Fq "IRC ring_last=list end (truncated)" "$d.log" \
    && grep -Fq "#c128 128 topic128" "$d/screen.txt" \
    && ! grep -Fq "#c129 129 topic129" "$d/screen.txt"; then
    pass_case "/list 322 output is bounded per response"
else
    fail_case "/list bounded case"
    fail_log list_bounded
fi

finish
