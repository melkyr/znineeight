#!/usr/bin/env bash
# measure_examples.sh - measure peak RSS for every examples/z98 entry.
#
# Usage:
#   ZIG=/path/to/seed-zig1_5_clean bash scripts/examples/measure_examples.sh [name ...]
#   OUT=/tmp/z98_example_rss (optional; default /tmp/z98_example_rss)
#
# Builds each example/deterministic driver with -osl (Linux 32-bit), runs it,
# and records peak RSS via GNU time. Windows-only examples are cross-built with
# the seeded no-CRT MinGW recipe and executed under Wine where available.
# One result line per entry is written to $OUT/results.tsv; logs stay under
# $OUT/<name>/.
set -u

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ZIG="${ZIG:-}"
OUT="${OUT:-/tmp/z98_example_rss}"
FILTER=("$@")

if [ -z "$ZIG" ] || [ ! -x "$ZIG" ]; then
    echo "usage: ZIG=/path/to/seed-zig1_5_clean bash scripts/examples/measure_examples.sh [name ...]" >&2
    exit 2
fi

mkdir -p "$OUT"
RESULTS="$OUT/results.tsv"
: > "$RESULTS"

want() {
    local name="$1"
    [ "${#FILTER[@]}" -eq 0 ] && return 0
    local x
    for x in "${FILTER[@]}"; do
        [ "$x" = "$name" ] && return 0
    done
    return 1
}

record() {
    local name="$1" rss="$2" rc="$3" note="${4:-}"
    local line
    line="$(printf '%s\t%s\t%s\t%s' "$name" "${rss:-NA}" "${rc:-NA}" "$note")"
    printf '%s\n' "$line" > "$OUT/$name.result"
    printf '%s\n' "$line"
}

build_linux() {
    local name="$1" entry="$2" flags="$3"
    local d="$OUT/$name"
    mkdir -p "$d" "$d/work" "$d/case"
    rm -rf "$d/work"; mkdir -p "$d/work"
    rm -f "$d/prog" "$d/zig.log" "$d/link.log"
    printf '%s\n' "$ZIG $flags -o $d $entry" > "$d/build.cmd"
    ( cd "$ROOT" && "$ZIG" $flags -o "$d/work" "$entry" ) >"$d/zig.log" 2>&1 || return 1
    sh "$d/work/build_target.sh" linux "$d/prog" >"$d/link.log" 2>&1 || return 2
    [ -x "$d/prog" ] || return 3
    return 0
}

run_measured() {
    local name="$1" cwd="$2" stdin="$3"
    shift 3
    local d="$OUT/$name"
    local tf="$d/time.log"
    printf '%q ' "$@" > "$d/run.cmd"
    printf 'cwd=%s stdin=%s\n' "$cwd" "$stdin" >> "$d/run.cmd"
    ( cd "$cwd" && /usr/bin/time -v -o "$tf" "$@" <"$stdin" >"$d/stdout.log" 2>"$d/stderr.log" )
    local rc=$?
    local rss
    rss="$(awk -F': ' '/Maximum resident set size/{print $2}' "$tf" 2>/dev/null | tr -d ' ')"
    record "$name" "${rss:-NA}" "$rc" "${RUN_NOTE:-}"
}

native() {
    local name="$1" entry="$2" flags="$3" cwd="$4" stdin="$5"
    shift 5
    want "$name" || return 0
    local d="$OUT/$name"
    if ! build_linux "$name" "$entry" "$flags"; then
        record "$name" "NA" "BUILD_FAIL" "see $d/zig.log/$d/link.log"
        return 0
    fi
    [ -r "$stdin" ] || { record "$name" "NA" "NO_STDIN" "$stdin unreadable"; return 0; }
    run_measured "$name" "$cwd" "$stdin" "$d/prog" "$@"
}

build_win() {
    local name="$1" entry="$2" libs="$3"
    local d="$OUT/$name"
    mkdir -p "$d" "$d/work" "$d/case"
    rm -rf "$d/work"; mkdir -p "$d/work"
    rm -f "$d/app.exe" "$d/cross.log"
    printf 'ROOT=%s DUMP_TARGET=-osw EXTRA_LIBS="%s" cross_nocrt.sh %s %s\n' "$ROOT" "$libs" "$ZIG" "$entry" > "$d/build.cmd"
    ( cd "$ROOT" && ROOT="$ROOT" DUMP_TARGET=-osw EXTRA_LIBS="$libs" \
        timeout 300 bash scripts/win32_cross/cross_nocrt.sh "$ZIG" "$entry" "$d/work" "$d/app.exe" ) \
        >"$d/cross.log" 2>&1 || return 1
    [ -f "$d/app.exe" ] || return 2
    return 0
}

wine_ensure() {
    if [ -n "$WINE_READY" ]; then
        return 0
    fi
    if [ -z "$Xvfb_ok" ]; then
        Xvfb :79 -screen 0 1024x768x24 -nolisten tcp >"$OUT/xvfb.log" 2>&1 &
        XVFB_PID=$!
        export DISPLAY=:79
        sleep 0.5
        Xvfb_ok=1
    fi
    export WINEARCH=win32 WINEDEBUG=-all WINEPREFIX="$OUT/wineprefix"
    timeout 40 xvfb-run -a wineboot -i >"$OUT/wineboot.log" 2>&1 || true
    WINE_READY=1
}

wine_measured() {
    local name="$1" cwd="$2" stdin="$3" exe="$4"
    shift 4
    wine_ensure
    run_measured "$name" "$cwd" "$stdin" wine "$exe" "$@"
}

# Windows/Wine-only helper (run_measured sees wine + args).
WINE_READY=""
Xvfb_ok=""
XVFB_PID=""

# --- native console and classic examples -----------------------------------
S=/dev/null
native days_in_month examples/z98/days_in_month/main.zig -fsafe "$ROOT" "$S"
native fibonacci examples/z98/fibonacci/main.zig -fsafe "$ROOT" "$S"
native func_ptr_return examples/z98/func_ptr_return/func_ptr_return.zig -fsafe "$ROOT" "$S"
native game_of_life examples/z98/game_of_life/main_lin.zig -fsafe "$OUT/game_of_life/case" "$S"
native heapsort examples/z98/heapsort/main.zig -fsafe "$ROOT" "$S"
native hello examples/z98/hello/main.zig -fsafe "$ROOT" "$S"
native json_parser examples/z98/json_parser/main.zig -fsafe "$ROOT/examples/z98/json_parser" "$S"
native json_parser_upgraded examples/z98/json_parser_upgraded/main.zig -fsafe "$ROOT/examples/z98/json_parser_upgraded" "$S"
native json_parser_workaround examples/z98/json_parser_workaround/main.zig -fsafe "$ROOT/examples/z98/json_parser_workaround" "$S"
native lisp_interpreter_adv examples/z98/lisp_interpreter_adv/main.zig -fsafe "$ROOT" "$S"
native lisp_interpreter_curr examples/z98/lisp_interpreter_curr/main.zig -fsafe "$ROOT" "$S"
native lisp_interpreter_upgraded examples/z98/lisp_interpreter_upgraded/main.zig -fsafe "$ROOT" "$S"
# lisp_interpreter is a known broken legacy variant (see its NOTES.md).
if want lisp_interpreter; then
    d="$OUT/lisp_interpreter"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux lisp_interpreter examples/z98/lisp_interpreter/main.zig -fsafe; then
        run_measured lisp_interpreter "$ROOT" "$S" "$d/prog"
    else
        record lisp_interpreter "NA" "BUILD_FAIL" "legacy lisp_interpreter build/link failed; see $d/zig.log/$d/link.log"
    fi
fi
if want lzw; then
    d="$OUT/lzw"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    printf 'c\nBANANA' > "$d/stdin.txt"
    if build_linux lzw examples/z98/lzw/main.zig -fsafe; then
        run_measured lzw "$ROOT" "$d/stdin.txt" "$d/prog"
    else
        record lzw "NA" "BUILD_FAIL" "see $d/zig.log/$d/link.log"
    fi
fi
native mandelbrot examples/z98/mandelbrot/mandelbrot.zig -fsafe "$ROOT" "$S"
native prime examples/z98/prime/main.zig -fsafe "$ROOT" "$S"
native quicksort examples/z98/quicksort/quicksort.zig -fsafe "$ROOT" "$S"
native sort_strings examples/z98/sort_strings/sort_strings.zig -fsafe "$ROOT" "$S"
native tco_defer examples/z98/tco_defer/main.zig -fsafe "$ROOT" "$S"
native tco_factorial examples/z98/tco_factorial/main.zig -fsafe "$ROOT" "$S"
native tco_return_try examples/z98/tco_return_try/main.zig -fsafe "$ROOT" "$S"
mkdir -p "$OUT/z9gb/case"
native z9gb examples/z98/z9gb/main.zig -ffast "$ROOT" "$S" --headless --frames 2 --fb-out "$OUT/z9gb/case/z9gb.fb"
native z9torr examples/z98/z9torr/testdata/ratelimit_test.zig -fsafe "$ROOT" "$S"

# --- rogue mud variants ----------------------------------------------------
if want rogue_mud; then
    d="$OUT/rogue_mud"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux rogue_mud examples/z98/rogue_mud/main.zig -fsafe; then
        run_measured rogue_mud "$ROOT" "$ROOT/examples/z98/rogue_mud/demo/canonical_feed.txt" "$d/prog"
    else
        record rogue_mud "NA" "BUILD_FAIL" "see $d/zig.log/$d/link.log"
    fi
fi
if want rogue_mud_upgraded; then
    d="$OUT/rogue_mud_upgraded"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux rogue_mud_upgraded examples/z98/rogue_mud_upgraded/main.zig -fsafe; then
        run_measured rogue_mud_upgraded "$ROOT" "$ROOT/examples/z98/rogue_mud_upgraded/demo/demo_feed.txt" "$d/prog"
    else
        record rogue_mud_upgraded "NA" "BUILD_FAIL" "see $d/zig.log/$d/link.log"
    fi
fi

# --- qrtool ----------------------------------------------------------------
if want qrtool; then
    d="$OUT/qrtool"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux qrtool examples/z98/qrtool/main.zig -ffast; then
        run_measured qrtool "$d/case" "$S" "$d/prog" HELLO hello.bmp
    else
        record qrtool "NA" "BUILD_FAIL" "see $d/zig.log/$d/link.log"
    fi
fi

# --- native driver entries ------------------------------------------------
if want z98arch; then
    d="$OUT/z98arch"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z98arch examples/z98/z98arch/tests/arch_test.zig -fsafe; then
        run_measured z98arch "$d/case" "$S" "$d/prog" "$ROOT/examples/z98/z98arch/tests/fixtures" "$d/case"
    else record z98arch NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi
if want z98dav; then
    d="$OUT/z98dav"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z98dav examples/z98/z98dav/tests/dav_test.zig -fsafe; then
        run_measured z98dav "$d/case" "$S" "$d/prog" "$ROOT/examples/z98/z98dav/tests/fixtures"
    else record z98dav NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi
if want z98epub; then
    d="$OUT/z98epub"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z98epub examples/z98/z98epub/tests/epub_test.zig -fsafe; then
        run_measured z98epub "$d/case" "$S" "$d/prog" "$ROOT/examples/z98/z98epub/tests/fixtures"
    else record z98epub NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi
if want z98feed; then
    d="$OUT/z98feed"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z98feed examples/z98/z98feed/tests/feed_test.zig -fsafe; then
        run_measured z98feed "$d/case" "$S" "$d/prog" "$ROOT/examples/z98/z98feed/tests/fixtures"
    else record z98feed NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi
if want z98sky; then
    d="$OUT/z98sky"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z98sky examples/z98/z98sky/tests/sky_test.zig -fsafe; then
        run_measured z98sky "$d/case" "$S" "$d/prog" "$ROOT/examples/z98/z98sky/tests/fixtures" "$d/case"
    else record z98sky NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi
if want z98up; then
    d="$OUT/z98up"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z98up examples/z98/z98up/tests/up_test.zig -fsafe; then
        run_measured z98up "$d/case" "$S" "$d/prog" "$ROOT/examples/z98/z98up/tests/fixtures" "$d/case"
    else record z98up NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi

# --- z98time ---------------------------------------------------------------
if want z98time; then
    d="$OUT/z98time"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    printf '[time]\nfloor=0\n' > "$d/case/z98time.ini"
    if build_linux z98time examples/z98/z98time/main.zig -ffast; then
        run_measured z98time "$d/case" "$S" "$d/prog" --status
    else record z98time NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi

# --- z98tls replay ---------------------------------------------------------
if want z98tls; then
    d="$OUT/z98tls"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z98tls examples/z98/z98tls/main.zig -fsafe; then
        F="$ROOT/examples/z98/z98tls/tests/fixtures"
        run_measured z98tls "$ROOT" "$S" "$d/prog" --probe pq.test --seed 305419896 \
          --store "$F/ca_store.bin" --clock 1800000000 --replay "$F/server_classical.bin"
    else record z98tls NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi

# --- z98zip ----------------------------------------------------------------
if want z98zip; then
    d="$OUT/z98zip"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z98zip examples/z98/z98zip/main.zig -ffast; then
        if build_linux z98zip_mkzip examples/z98/z98zip/tests/mkzip.zig -ffast; then
            "$OUT/z98zip_mkzip/prog" "$d/case" > "$d/mkzip.out" 2>&1 || true
            if [ -f "$d/case/good.zip" ]; then
                run_measured z98zip "$d/case" "$S" "$d/prog" list good.zip
            else record z98zip NA FIXTURE_FAIL "mkzip did not generate good.zip"; fi
        else record z98zip NA FIXTURE_FAIL "mkzip build failed"; fi
    else record z98zip NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi

# --- z9dbg / z9edit / z9git / z9play / z9zstddecomp -----------------------
if want z9dbg; then
    d="$OUT/z9dbg"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z9dbg examples/z98/z9dbg/tests/dbg_test.zig -fsafe; then
        run_measured z9dbg "$ROOT" "$S" "$d/prog" coff .
    else record z9dbg NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi
if want z9edit; then
    d="$OUT/z9edit"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z9edit examples/z98/z9edit/tests/errtab_test.zig -osl; then
        run_measured z9edit "$ROOT" "$S" "$d/prog"
    else record z9edit NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi
if want z9git; then
    d="$OUT/z9git"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z9git examples/z98/z9git/main.zig -fsafe; then
        rm -rf "$d/case/clone"
        run_measured z9git "$ROOT" "$S" "$d/prog" clone examples/z98/z9git/tests/testdata/packed_repo "$d/case/clone"
    else record z9git NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi
if want z9play; then
    d="$OUT/z9play"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z9play examples/z98/z9play/main.zig -fsafe; then
        run_measured z9play "$ROOT" "$S" "$d/prog" --info "$ROOT/examples/z98/z9play/testdata/short.ogg"
    else record z9play NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi
if want z9zstddecomp; then
    d="$OUT/z9zstddecomp"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z9zstddecomp examples/z98/z9zstddecomp/main.zig -fsafe; then
        rm -f "$d/plain.out"
        run_measured z9zstddecomp "$ROOT" "$S" "$d/prog" "$ROOT/examples/z98/z9zstddecomp/tests/fixtures/plain.zst" "$d/plain.out"
    else record z9zstddecomp NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi

# --- undersanded native ----------------------------------------------------
if want undersanded; then
    d="$OUT/undersanded"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux undersanded examples/z98/undersanded/undtool_native.zig '-fsafe -W -osl'; then
        run_measured undersanded "$ROOT" "$S" "$d/prog" --test-rules
    else record undersanded NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi

# --- z98mud server ---------------------------------------------------------
if want mud_server; then
    d="$OUT/mud_server"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux mud_server examples/z98/mud_server/main.zig -fsafe; then
        tf="$d/time.log"
        ( cd "$ROOT" && /usr/bin/time -v -o "$tf" timeout 4 "$d/prog" >"$d/stdout.log" 2>"$d/stderr.log" ) &
        spid=$!
        sleep 0.5
        {
            exec 3<>/dev/tcp/127.0.0.1/4000 || exit 1
            while IFS= read -r line; do
                printf '%s\r\n' "$line" >&3
                sleep 0.05
            done < "$ROOT/examples/z98/mud_server/demo/canonical_feed.txt"
            exec 3>&-
        } >"$d/cli.out" 2>"$d/session.err" || true
        wait "$spid" 2>/dev/null || true
        src=$?
        rss="$(awk -F': ' '/Maximum resident set size/{print $2}' "$tf" 2>/dev/null | tr -d ' ')"
        record mud_server "${rss:-NA}" "${src:-124}" "timeout 4 server driven by canonical session feed"
    else record mud_server NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi

# --- tls_demo local HTTPS server ------------------------------------------
if want tls_demo; then
    d="$OUT/tls_demo"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux tls_demo examples/z98/demo/tls_demo/main.zig -fsafe; then
        printf 'tls post echo body\n' > "$d/case/post_body.txt"
        CERT="$ROOT/examples/z98/demo/tls_demo/tests/certs"
        python3 "$ROOT/examples/z98/demo/tls_demo/tests/https_echo.py" --port 18443 \
          --cert "$CERT/localhost.pem" --key "$CERT/localhost.key" >"$d/server.log" 2>&1 &
        spid=$!
        sleep 0.6
        run_measured tls_demo "$d/case" "$S" "$d/prog" --post https://localhost:18443/echo \
          --body post_body.txt --content-type text/plain --accept text/plain \
          --store "$CERT/store.bin" --clock 1893456000
        kill "$spid" 2>/dev/null || true
        wait "$spid" 2>/dev/null || true
    else record tls_demo NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi

# --- wireguard demo (config-error smoke; kernel WireGuard unavailable) -----
if want wireguard_demo; then
    d="$OUT/wireguard_demo"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux wireguard_demo examples/z98/demo/wireguard_demo/main.zig -fsafe; then
        RUN_NOTE="config-error smoke; kernel WireGuard unavailable" \
          run_measured wireguard_demo "$d/case" "$S" "$d/prog" wg.conf
    else record wireguard_demo NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi

# --- Windows/Wine examples -------------------------------------------------
if want gfx_demo; then
    d="$OUT/gfx_demo"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_win gfx_demo examples/z98/gfx_demo/main.zig "-luser32 -lgdi32"; then
        wine_measured gfx_demo "$d/case" "$S" "$d/app.exe" --smoke 30 --dump-grid
    else record gfx_demo NA BUILD_FAIL "see $d/cross.log"; fi
fi
if want z98res; then
    d="$OUT/z98res"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_win z98res examples/z98/z98res/main.zig "-luser32 -lshell32 -lwsock32 -ladvapi32 -lgdi32"; then
        cp "$d/app.exe" "$d/case/z98res.exe"
        wine_measured z98res "$d/case" "$S" "$d/case/z98res.exe" --self-test
    else record z98res NA BUILD_FAIL "see $d/cross.log"; fi
fi
if want z98shot; then
    d="$OUT/z98shot"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_win z98shot examples/z98/z98shot/main.zig "-luser32 -lgdi32 -lshell32 -ladvapi32"; then
        cp "$d/app.exe" "$d/case/z98shot.exe"
        cp "$ROOT/examples/z98/z98shot/tests/fixtures/sample.ppm" "$d/case/sample.ppm"
        wine_measured z98shot "$d/case" "$S" "$d/case/z98shot.exe" --out pnm_out --pnm sample.ppm
    else record z98shot NA BUILD_FAIL "see $d/cross.log"; fi
fi
if want z98view; then
    if build_linux z98view examples/z98/z98view/tests/budget_test.zig -ffast; then
        run_measured z98view "$ROOT" "$S" "$OUT/z98view/prog"
    else record z98view NA BUILD_FAIL "see $OUT/z98view/zig.log"; fi
fi
if want z98wall; then
    d="$OUT/z98wall"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_linux z98wall examples/z98/z98wall/tests/cache_test.zig -ffast; then
        run_measured z98wall "$ROOT" "$S" "$d/prog" selftest "$d/case"
    else record z98wall NA BUILD_FAIL "see $d/zig.log/$d/link.log"; fi
fi
if want z98clip; then
    d="$OUT/z98clip"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_win z98clip examples/z98/z98clip/main.zig "-lwsock32 -luser32 -lshell32 -ladvapi32 -lgdi32"; then
        cp "$d/app.exe" "$d/case/z98clip.exe"
        printf '[resident]\nautostart=0\nstate_dir=STATE\n[clip]\nclip_enabled=0\n' > "$d/case/resident.ini"
        wine_measured z98clip "$d/case" "$S" "$d/case/z98clip.exe"
    else record z98clip NA BUILD_FAIL "see $d/cross.log"; fi
fi
if want z98drop; then
    d="$OUT/z98drop"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_win z98drop examples/z98/z98drop/main.zig "-lwsock32 -luser32 -lshell32 -ladvapi32 -lgdi32"; then
        cp "$d/app.exe" "$d/case/z98drop.exe"
        printf '[drop]\nhost=\nport=18080\ninbox=INBOX\noutbox=OUTBOX\nmax_file_mb=32\nmax_conn=4\n' > "$d/case/resident.ini"
        # Server does not self-exit; run under timeout and measure Wine wrapper.
        if [ -z "${WINE_READY:-}" ]; then
            Xvfb :79 -screen 0 1024x768x24 -nolisten tcp >"$OUT/xvfb.log" 2>&1 &
            XVFB_PID=$!
            export DISPLAY=:79
            sleep 0.5
            Xvfb_ok=1
            export WINEARCH=win32 WINEDEBUG=-all WINEPREFIX="$OUT/wineprefix"
            timeout 40 xvfb-run -a wineboot -i >"$OUT/wineboot.log" 2>&1 || true
            WINE_READY=1
        fi
        tf="$d/time.log"
        ( cd "$d/case" && /usr/bin/time -v -o "$tf" timeout 3 wine "$d/case/z98drop.exe" </dev/null >"$d/stdout.log" 2>"$d/stderr.log" ) || true
        rss="$(awk -F': ' '/Maximum resident set size/{print $2}' "$tf" 2>/dev/null | tr -d ' ')"
        record z98drop "${rss:-NA}" "124" "Wine server 3s timeout"
    else record z98drop NA BUILD_FAIL "see $d/cross.log"; fi
fi
if want z98gem; then
    d="$OUT/z98gem"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_win z98gem examples/z98/z98gem/tests/gem_replay.zig "-lwsock32 -luser32 -lgdi32"; then
        cp "$ROOT/examples/z98/z98gem/tests/fixtures/server.bin" "$d/case/"
        cp "$ROOT/examples/z98/z98gem/tests/fixtures/known_hosts.ini" "$d/case/"
        cp "$ROOT/examples/z98/z98gem/tests/fixtures/response.gmi" "$d/case/"
        cp "$ROOT/examples/z98/z98gem/tests/fixtures/events.txt" "$d/case/"
        wine_measured z98gem "$d/case" "$S" "$d/app.exe" --test-events events.txt gemini://pq.test/
    else record z98gem NA BUILD_FAIL "see $d/cross.log"; fi
fi
if want z98irc; then
    d="$OUT/z98irc"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_win z98irc examples/z98/z98irc/tests/z98irc_replay.zig "-lwsock32 -luser32 -lgdi32"; then
        cp "$ROOT/examples/z98/z98irc/tests/fixtures/server.bin" "$d/case/"
        cp "$ROOT/examples/z98/z98irc/tests/fixtures/profile.ini" "$d/case/"
        cp "$ROOT/examples/z98/z98irc/tests/fixtures/events.txt" "$d/case/"
        wine_measured z98irc "$d/case" "$S" "$d/app.exe" --test-events events.txt
    else record z98irc NA BUILD_FAIL "see $d/cross.log"; fi
fi
if want z98print; then
    d="$OUT/z98print"; rm -rf "$d"; mkdir -p "$d/work" "$d/case"
    if build_win z98print examples/z98/z98print/tests/z98print_harness.zig "-lwsock32 -luser32 -lgdi32"; then
        cp -R "$ROOT/examples/z98/z98print/tests/fixtures/." "$d/case/"
        wine_measured z98print "$d/case" "$S" "$d/app.exe" --test-events events.txt ipp://print.test/
    else record z98print NA BUILD_FAIL "see $d/cross.log"; fi
fi

# aggregate per-case results
: > "$RESULTS"
for f in "$OUT"/*.result; do
    [ -f "$f" ] && cat "$f" >> "$RESULTS"
done

if [ -n "${XVFB_PID:-}" ]; then
    kill "$XVFB_PID" 2>/dev/null || true
fi

echo "RESULT_COUNT=$(wc -l < "$RESULTS")"
echo "RESULTS=$RESULTS"
