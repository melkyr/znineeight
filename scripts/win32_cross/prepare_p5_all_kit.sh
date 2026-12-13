#!/bin/sh
# prepare_p5_all_kit.sh - generate one P5 kit for every milestone.
#
# Output (git-ignored):
#   lin_bin/p5_all_kit/
#     README.txt
#     cookbook.md
#     manifest.txt
#     prebuilt/<app>/<app>.exe + minimal config/sample + tests/
#     src/<app>/ emitted C/H, runtime, OWC/MinGW/MSVC wrappers + tests/
#
# The prebuilt tree is no-CRT MinGW PE32 built with the v177 seed compiler.
# The source tree is the existing M4 source kit plus z98time, so OWC/MinGW/MSVC
# wrappers are available. No EXE/OBJ/log is placed in the source tree.
#
# Env:
#   ZIG  seed compiler (default /tmp/p5post_owc_ui/zig1_5_clean)
#   KIT  output directory (default <repo>/lin_bin/p5_all_kit)
#
# Run from anywhere. Exit non-zero on generation or build failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ZIG="${ZIG:-/tmp/p5post_owc_ui/zig1_5_clean}"
KIT="${KIT:-$ROOT/lin_bin/p5_all_kit}"
BUILD="$KIT/.build"
SRC="$KIT/src"
PRE="$KIT/prebuilt"

fail() {
    echo "P5_ALL_KIT FAIL: $1"
    exit 1
}

[ -x "$ZIG" ] || fail "compiler not found or not executable: $ZIG"
case "$KIT" in
    ""|"/"|".") fail "refusing unsafe KIT path: '$KIT'" ;;
esac

write_crlf() {
    while IFS= read -r line; do
        printf '%s\r\n' "$line"
    done
}

# app|milestone|entry|libs
app_rows() {
    cat <<'EOF'
z98time|M1|examples/z98/z98time/main.zig|-lkernel32 -lwinmm -lwsock32
qrtool|M1|examples/z98/qrtool/main.zig|-lkernel32 -luser32 -lgdi32
z98res|M2|examples/z98/z98res/main.zig|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32
z98drop|M2|examples/z98/z98drop/main.zig|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32
z98shot|M2|examples/z98/z98shot/main.zig|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32
z98view|M3|examples/z98/z98view/main.zig|-lkernel32 -lwinmm -luser32 -lgdi32 -lshell32 -ladvapi32
z98wall|M3|examples/z98/z98wall/main.zig|-lkernel32 -lwinmm -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32
z98zip|M3|examples/z98/z98zip/main.zig|-lkernel32 -lwinmm
z98tls|M4B|examples/z98/z98tls/main.zig|-lkernel32 -lwsock32
tls_demo|M4B|examples/z98/demo/tls_demo/main.zig|-lkernel32 -lwsock32
z98arch|M4C|examples/z98/z98arch/main.zig|-lkernel32 -lwsock32
z98sky|M4C|examples/z98/z98sky/main.zig|-lkernel32 -lwsock32
z98up|M4C|examples/z98/z98up/main.zig|-lkernel32 -lwsock32
z98clip|M4C|examples/z98/z98clip/main.zig|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32
z98gem|M4D|examples/z98/z98gem/main.zig|-lkernel32 -luser32 -lgdi32 -lwsock32
z98irc|M4D|examples/z98/z98irc/main.zig|-lkernel32 -luser32 -lgdi32 -lwsock32
z98print|M4D|examples/z98/z98print/main.zig|-lkernel32 -luser32 -lgdi32 -lwsock32
EOF
}

app_tests_dir() {
    case "$1" in
        tls_demo) echo "examples/z98/demo/tls_demo/tests" ;;
        *) echo "examples/z98/$1/tests" ;;
    esac
}

copy_tests() {
    app="$1"
    dest="$2"
    src_tests="$(app_tests_dir "$app")"
    if [ -d "$ROOT/$src_tests" ]; then
        mkdir -p "$dest" || fail "mkdir $dest"
        cp -R "$ROOT/$src_tests/." "$dest/" || fail "copy tests for $app"
    fi
}

copy_configs() {
    app="$1"
    dest="$2"
    case "$app" in
        z98time)
            [ -f "$SRC/z98time/z98time.ini.sample" ] && cp "$SRC/z98time/z98time.ini.sample" "$dest/z98time.ini"
            ;;
        z98wall)
            [ -f "$SRC/z98wall/wall.ini.sample" ] && cp "$SRC/z98wall/wall.ini.sample" "$dest/wall.ini"
            ;;
        z98res|z98clip)
            [ -f "$SRC/z98res/resident.ini.sample" ] && cp "$SRC/z98res/resident.ini.sample" "$dest/resident.ini"
            ;;
        z98irc)
            cp "$ROOT/examples/z98/z98irc/tests/fixtures/profile.ini" "$dest/profile.ini.sample" || true
            {
                echo "server=irc.libera.chat"
                echo "port=6697"
                echo "nick=z98test"
                echo "user=z98test"
                echo "realname=Z98 IRC Test"
                echo "channel=#z98"
                echo "cred_file=z98irc.cred"
                echo "time_state=time_state.ini"
            } | write_crlf > "$dest/profile.ini"
            ;;
        z98gem)
            cp "$ROOT/examples/z98/z98gem/tests/fixtures/known_hosts.ini" "$dest/known_hosts.ini.sample" || true
            ;;
        z98print)
            cp "$ROOT/examples/z98/z98print/tests/fixtures/known_hosts.ini" "$dest/known_hosts.ini.sample" || true
            ;;
        tls_demo)
            cp "$ROOT/examples/z98/demo/tls_demo/ca_store.bin" "$dest/ca_store.bin" || true
            ;;
        z98tls)
            cp -R "$ROOT/examples/z98/z98tls/tests/fixtures/." "$dest/" || true
            ;;
    esac
}

copy_samples() {
    app="$1"
    dest="$2"
    case "$app" in
        z98view|z98wall)
            cp "$ROOT/examples/z98/z98view/tests/fixtures/img.bmp" "$dest/sample.bmp" || true
            ;;
        z98arch|z98sky)
            cp "$ROOT/examples/z98/z98view/tests/fixtures/img.png" "$dest/sample.png" || true
            ;;
        z98print)
            cp "$ROOT/examples/z98/z98print/tests/fixtures/page.ps" "$dest/sample.ps" || true
            cp "$ROOT/examples/z98/z98print/tests/fixtures/image.png" "$dest/sample.png" || true
            ;;
        z98up)
            printf 'test upload file\n' > "$dest/sample.txt"
            ;;
    esac
}

write_prebuilt_readme() {
    app="$1"
    dir="$2"
    {
        echo "$app - prebuilt"
        echo ""
        echo "Run $app.exe from this folder."
        echo "If a .ini or .sample file is here, read it before running."
        echo "The tests folder has recorded files used by the source kit test scripts."
        echo ""
        echo "This is a test build. It has no live-service or Win98 hardware claim."
    } | write_crlf > "$dir/README.txt"
}

# ---- clean and make the two trees -----------------------------------------
echo "== clean $KIT =="
rm -rf "$KIT" || fail "remove old kit"
mkdir -p "$SRC" "$PRE" "$BUILD" || fail "mkdir kit"
app_rows > "$BUILD/apps" || fail "write app list"

# ---- source tree: M4 source kit, then add z98time --------------------------
echo "== source kit: M4 apps =="
KIT="$SRC" ZIG="$ZIG" sh "$ROOT/scripts/win32_cross/prepare_p5_m4_kit.sh" \
    || fail "M4 source kit generation failed"

echo "== source kit: add z98time =="
TIME_KIT="$BUILD/time_src"
KIT="$TIME_KIT" ZIG="$ZIG" sh "$ROOT/scripts/win32_cross/prepare_p5_m2_kit.sh" \
    || fail "M2 z98time source generation failed"
[ -d "$TIME_KIT/z98time" ] || fail "z98time source dir missing"
cp -R "$TIME_KIT/z98time" "$SRC/z98time" || fail "copy z98time source"
rm -rf "$TIME_KIT"

# Copy fixtures/tests into the source tree for every app.
while IFS='|' read -r app milestone entry libs; do
    [ -n "$app" ] || continue
    copy_tests "$app" "$SRC/$app/tests"
done < "$BUILD/apps"

# ---- prebuilt tree: no-CRT PE32 for every app ------------------------------
echo "== prebuilt: no-CRT builds =="
mkdir -p "$BUILD/logs" || fail "mkdir build logs"
while IFS='|' read -r app milestone entry libs; do
    [ -n "$app" ] || continue
    [ -f "$ROOT/$entry" ] || fail "entry missing: $entry"
    outdir="$PRE/$app"
    mkdir -p "$outdir" || fail "mkdir $outdir"
    log="$BUILD/logs/$app.log"
    echo "== build $app ($milestone) =="
    if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_CFLAGS="-O2" EXTRA_LIBS="$libs" \
        bash "$ROOT/scripts/win32_cross/cross_nocrt.sh" \
        "$ZIG" "$entry" "$BUILD/work/$app" "$outdir/$app.exe" \
        >"$log" 2>&1; then
        echo "build failed: $app"
        sed -n '1,80p' "$log"
        fail "prebuilt build failed: $app"
    fi
    [ -f "$outdir/$app.exe" ] || fail "prebuilt EXE missing: $app"
    copy_configs "$app" "$outdir"
    copy_samples "$app" "$outdir"
    copy_tests "$app" "$outdir/tests"
    write_prebuilt_readme "$app" "$outdir"
done < "$BUILD/apps"

# ---- manifest --------------------------------------------------------------
{
    echo "# P5 all-milestones kit manifest"
    echo "# app|milestone|source_entry|prebuilt_exe|source_dir|prebuilt_dir"
    while IFS='|' read -r app milestone entry libs; do
        [ -n "$app" ] || continue
        echo "$app|$milestone|$entry|prebuilt/$app/$app.exe|src/$app|prebuilt/$app"
    done < "$BUILD/apps"
} > "$KIT/manifest.txt" || fail "write manifest"

# ---- plain-English top-level docs -----------------------------------------
cat > "$KIT/README.txt" <<'EOF'
P5 ALL-MILESTONES TEST KIT
==========================

This kit has two folders.

1. prebuilt
   Ready-to-run Windows programs. Open a program folder and double-click the
   EXE. Keep the EXE in its own folder; the settings files live beside it.

2. src
   Source code and build files. Use this folder if you want to build the
   programs yourself with OpenWatcom, MinGW, or MSVC.

Start with cookbook.md. It tells you what to open and what to type.

Every program is a test build. Nothing here proves real Windows 98 hardware,
OpenWatcom, MSVC, or live Internet services.

Seed: v177. This kit is for testing only.
EOF
write_crlf < "$KIT/README.txt" > "$KIT/README.txt.crlf" && mv "$KIT/README.txt.crlf" "$KIT/README.txt"

cat > "$KIT/cookbook.md" <<'EOF'
# P5 all-milestones field-test cookbook

This is an operator field guide, not build theory and not API documentation.
It tells you how to run each program in a way that does useful work or proves a
specific behaviour, what success looks like, and what to record when it fails.

Use `prebuilt` first. Use `src` only when you want to build the programs
yourself with OpenWatcom, MinGW, or MSVC.

## 1. Copy and start

Copy the whole `p5_all_kit` folder to the test machine. This example assumes
`C:\P5KIT`; use your real folder if it is different.

Do not run a program from a read-only CD, a network share, or the desktop.
Keep every EXE in its own folder with its `.ini` and sample files.

Open a Command Prompt and switch to the kit like this:

```bat
C:
cd \P5KIT
dir
```

Use `C:` first. On Windows 98, the `cd` drive-switch option is not reliable.

The `tests` folders are maintainer evidence for a Linux/Wine host. Do not
double-click them on Windows 98. The field tests in this cookbook use the EXEs.

## 2. Short smoke test

This is the fast check. Do the commands in each app section for the real
workflow.

| App | Fast command | Pass when |
|---|---|---|
| `z98time` | `z98time.exe --status` | it prints a time/state report and exits 0 |
| `qrtool` | `qrtool.exe HELLO Q.BMP` | `Q.BMP` exists and scans as `HELLO` |
| `z98shot` | `z98shot.exe --out . --delay 1000 --cursor` | a new `SHOT.BMP` shows the screen |
| `z98view` | `z98view.exe sample.bmp` | the image opens; Esc closes it |
| `z98wall` | `z98wall.exe --once sample.bmp` | desktop wallpaper changes and `wall.bmp` exists |
| `z98zip` | `z98zip.exe list YOUR.ZIP` | entries are listed, not `not a zip archive` |
| `z98tls` | `z98tls.exe --probe pq.test --replay server_pq.bin --seed 305419896 --store ca_store.bin --clock 1800000000` | `tls_group=x25519mlkem768` |
| `tls_demo` | `tls_demo.exe --pq https://www.google.com/` | HTTPS body and `tls_group=` line print |
| `z98drop` | `z98drop.exe --qr` | a QR window and `http://.../?t=` URL appear |
| `z98clip` | enable `[clip]` then `z98clip.exe` | a QR window and `clipboard sharing active` appear |
| `z98res` | `z98res.exe` | tray icon and menu appear |
| `z98arch` | `z98arch.exe --set-key YOUR_ACCESS:YOUR_SECRET` then `z98arch.exe sample.png` | item/file URLs and a QR are printed |
| `z98sky` | `z98sky.exe --set-app-password YOUR_HANDLE:YOUR_APP_PASSWORD` then `z98sky.exe sample.png` | a post URL and QR are printed |
| `z98up` | `z98up.exe --set-client YOUR_ID:YOUR_SECRET` then `z98up.exe --youtube MYVIDEO.MP4` | device URL/code and QR; upload finishes after consent |
| `z98gem` | `z98gem.exe gemini://geminiprotocol.net/` | page text renders; links work; TOFU prompt appears |
| `z98irc` | `z98irc.exe` | TLS 1.3 connect, join, messages, and topic appear |
| `z98print` | `z98print.exe --list ipp://YOUR_CUPS_HOST` | printer names are listed |

## 3. Before live network tests

1. Run `z98time.exe --ensure` or `z98time.exe --set-manual YYYY-MM-DDTHH:MM:SSZ`
   so certificate and OAuth checks see a plausible clock.
2. Check the network card, DNS, and that port 443 is reachable.
3. Do not test with real passwords on a shared machine.
4. Publishing tools store credentials beside the EXE. Use `--forget` when done.
5. Do not send `crash.dmp` or credential files in a bug report.

## 4. App field guide

### z98time - repair or inspect the clock

Useful result: make HTTPS and OAuth work on a machine with a dead CMOS clock,
or inspect what the clock layer believes.

```bat
C:
cd \P5KIT\prebuilt\z98time
z98time.exe --status
z98time.exe --ensure
z98time.exe --query
z98time.exe --set-manual 2026-01-01T00:00:00Z
```

Pass: `--status` prints RTC, state, source, and validity; `--ensure` exits 0
with `ready` when the clock is usable; `--query` prints `server=`, `unix=`,
`offset_ms=`, `rtt_ms=`, and `stratum=`; `--set-manual` sets the clock.

If there is no network, use `--set-manual` and continue. Do not trust
`approximate` unless you deliberately enabled `allow_approximate=true`.

### qrtool - make a scannable QR BMP

Useful result: put a URL or short text on screen as a real QR code.

```bat
C:
cd \P5KIT\prebuilt\qrtool
qrtool.exe --capacity
qrtool.exe HELLO Q.BMP
qrtool.exe https://example.com URL.BMP
```

Pass: `--capacity` prints the version table; `Q.BMP` and `URL.BMP` exist and
scan with a phone. Payload limit is 134 bytes at ECC L.

`qrtool.exe HELLO --show` is Windows-only and opens an 80x40 preview. Press
`q`, `Q`, or Esc to close it.

### z98res - resident tray hub

Useful result: one tray icon that owns clock sync, drop, screenshot, wallpaper,
photo ingest, LAN selection, clipboard sharing, and publish launchers.

First make the hub usable. The tray menu looks for its worker EXEs beside
`z98res.exe`, not in the sibling folders:

```bat
C:
cd \P5KIT\prebuilt\z98res
copy ..\z98wall\z98wall.exe .
copy ..\z98shot\z98shot.exe .
copy ..\z98clip\z98clip.exe .
copy ..\z98arch\z98arch.exe .
copy ..\z98sky\z98sky.exe .
copy ..\z98up\z98up.exe .
copy ..\z98wall\wall.ini .
notepad resident.ini
```

In `resident.ini`, at minimum check:

```ini
[drop]
inbox=C:\INBOX
outbox=C:\OUTBOX
[shot]
outdir=C:\OUTBOX
[clip]
clip_enabled=1
```

Create the folders if needed, then run:

```bat
mkdir C:\INBOX
mkdir C:\OUTBOX
mkdir C:\Z98
z98res.exe
```

Useful tests from the tray menu:

- **Refresh wallpaper now** - should launch `z98wall.exe --once`; desktop changes.
- **Show drop QR** - shows a QR for the in-process drop listener; no second
  listener starts.
- **Choose LAN address** - lists private addresses and saves `lan_ip=`.
- **Capture screenshot** - writes `SHOT.BMP` or `SHOT~N.BMP` to the shot outdir.
- **Share clipboard** - starts `z98clip.exe`; edit `[clip] clip_enabled=1` first.
- **Open inbox/outbox** - should open the configured folders.
- **Publish menus** - launch `z98arch.exe`, `z98sky.exe`, or `z98up.exe`. The
  sample has empty `args=`; set `args=C:\PICS\sample.png` (or your file) in the
  matching `[menu.N]` section, or run those CLIs directly.

Pass: tray menu works, the wall worker exits, the QR window closes on Esc or
click, and the resident keeps running.

### z98drop - transfer files with a browser or phone

Useful result: upload a file from another machine or phone to this PC, and
download screenshots back.

```bat
C:
cd \P5KIT\prebuilt\z98drop
z98drop.exe --qr
```

Scan the QR or open the printed `http://HOST:PORT/?t=TOKEN` URL. Use the upload
form, then check the configured inbox. Visit `/shots` to list BMP screenshots.

Pass: the page loads with the token, a small upload lands in the inbox, and a
wrong token returns 403. `drop.log` records the same status lines.

### z98shot - save a screenshot

Useful result: capture the screen to a BMP for a bug report or wallpaper test.

```bat
C:
cd \P5KIT\prebuilt\z98shot
z98shot.exe --out . --delay 1000 --cursor
```

Pass: a new `SHOT.BMP` appears after the delay; it opens in `z98view`. Existing
names become `SHOT~1.BMP`, `SHOT~2.BMP`, and so on.

### z98view - inspect an image

Useful result: open a PNG, JPEG, GIF, BMP, TGA, or PNM, fit it, or export what
the viewer shows.

```bat
C:
cd \P5KIT\prebuilt\z98view
z98view.exe sample.bmp
z98view.exe sample.bmp --fit
z98view.exe sample.bmp --save OUT.BMP
z98view.exe sample.bmp --save OUT.BMP --esc-test
```

Pass: the image appears and Esc closes it; `--fit` preserves aspect ratio with
bars; `--save` writes a 24-bit BMP; `--esc-test` prints `z98view: esc-test ok`
and exits 0.

Interlaced PNG and progressive JPEG are rejected with a conversion message.
That is expected; use a basic PNG/JPEG/BMP.

### z98wall - set wallpaper and calendar

Useful result: fit a picture to the actual screen, add the top-right calendar,
write `wall.bmp`, and set it as the wallpaper.

```bat
C:
cd \P5KIT\prebuilt\z98wall
z98wall.exe --once sample.bmp
```

Pass: the desktop wallpaper changes, `wall.bmp` appears in the current folder,
and the calendar matches the PC's local date. `credit=` in `wall.ini` adds an
optional line.

For the configured worker test, edit `wall.ini` `folder=C:\PICS`, put images
there, then run `z98wall.exe --once` with no image. For photo ingest, put an
image in `C:\PICS\COLLECT\INBOX` and let `z98res` poll it.

### z98zip - list and extract a ZIP

Useful result: inspect an archive and extract it safely.

```bat
C:
cd \P5KIT\prebuilt\z98zip
z98zip.exe list C:\DOWNLOADS\YOUR.ZIP
mkdir C:\OUTDIR
z98zip.exe extract C:\DOWNLOADS\YOUR.ZIP C:\OUTDIR
```

Pass: `list` prints one line per entry with method and sizes; `extract` reports
the entry count and files appear under `C:\OUTDIR`. Traversal, absolute paths,
drive/ADS paths, and CRC failures are rejected.

No sample ZIP is shipped. Copy any small ZIP from another machine. The
`tests` folder is for the Linux/Wine recorded gate, not for Win98.

### z98tls - probe TLS and PQ negotiation

Useful result: prove that this machine can negotiate modern TLS and record
whether a server selected a PQ hybrid group or classical fallback.

Live:

```bat
C:
cd \P5KIT\prebuilt\z98tls
z98tls.exe --probe example.com
z98tls.exe --probe example.com --json
```

Offline recorded test:

```bat
z98tls.exe --probe pq.test --replay server_classical.bin --seed 305419896 --store ca_store.bin --clock 1800000000
z98tls.exe --probe pq.test --replay server_pq.bin --seed 305419896 --store ca_store.bin --clock 1800000000
```

Pass: live prints `tls_version=`, `tls_group=`, `cert_sig=`, and
`fallback=`; the classical replay prints `fallback=true`; the PQ replay prints
`tls_group=x25519mlkem768` and `fallback=false`. `--json` emits one object.

### tls_demo - HTTPS GET/POST demo

Useful result: prove a full HTTPS request, or test the opt-in PQ and AES-256
offers.

```bat
C:
cd \P5KIT\prebuilt\tls_demo
tls_demo.exe https://www.google.com/
tls_demo.exe --pq https://www.google.com/
tls_demo.exe --aes256 https://www.google.com/
tls_demo.exe --post https://httpbin.org/post --body sample.txt
```

Pass: the response body prints and `tls_group=` / `tls_fallback=` are shown. If
the PC clock is wrong, run `z98time.exe --ensure` first or pass a correct
`--clock` value.

This demo does not follow 301/302 redirects by itself. Use a URL that returns
the final document.

### z98arch - publish an image to Internet Archive

Useful result: upload an image and get item, file, and metadata URLs plus a
scannable QR.

```bat
C:
cd \P5KIT\prebuilt\z98arch
z98arch.exe --set-key YOUR_ACCESS:YOUR_SECRET
z98arch.exe sample.png
z98arch.exe --forget
```

Pass: the upload prints item/file/metadata URLs and writes `z98arch-qr.bmp`.
`--set-key` stores `z98arch.cred` beside the EXE; `--forget` removes it.

This is a live-service test. Do not run it with someone else's key. Files at or
above 4 GiB are rejected before any upload.

### z98sky - publish an image to Bluesky

Useful result: create a Bluesky post with one image and get its public URL.

```bat
C:
cd \P5KIT\prebuilt\z98sky
z98sky.exe --set-app-password YOUR_HANDLE:YOUR_APP_PASSWORD
z98sky.exe sample.png
z98sky.exe --forget
```

Pass: the session is created, the image is downscaled/uploaded if needed, the
post URL prints, and `z98sky-qr.bmp` is written. The text is ASCII and at most
300 bytes.

Use an app password, not your main Bluesky password. Delete
`known_hosts.ini.sample` or ignore it unless you are running the recorded test;
it contains the test host `pq.test`, not a real Bluesky pin.

### z98up - upload a video to YouTube

Useful result: complete the Google device flow and upload a resumable video.

```bat
C:
cd \P5KIT\prebuilt\z98up
z98up.exe --set-client YOUR_CLIENT_ID:YOUR_CLIENT_SECRET
z98up.exe --youtube C:\VIDEO\MYVIDEO.MP4
```

The first upload prints a verification URL, a large user code, and a QR. Open
the URL on a phone or browser, enter the code, and approve access. The app then
uploads in 262144-byte chunks and reports progress.

Pass: the device flow completes, the video is uploaded, and the app prints
`watch:`. `z98up.state` lets a restart resume the same session. Use
`z98up.exe --paste-refresh-token TOKEN` only if you already have a refresh
token. `--forget` removes client, token, and state.

`sample.txt` is only a recorded-test body. Use a small real video for a useful
upload.

### z98clip - pass clipboard text to a phone

Useful result: share a URL or short text with a phone over the LAN, or paste
text from the phone to the PC.

First edit `resident.ini` beside `z98clip.exe`:

```ini
[clip]
clip_enabled=1
clip_ttl=300
host=
port=8081
```

Then run:

```bat
C:
cd \P5KIT\prebuilt\z98clip
z98clip.exe
```

Pass: a tray tip and QR window appear; the phone page loads; text copied on the
PC appears in the phone textarea; text posted from the phone becomes the PC
clipboard. The sharing session ends at `clip_ttl` (default 300 seconds).

`clip_enabled=1` is required. With `0`, the app exits without starting.

### z98gem - browse a Gemini capsule

Useful result: read Gemini pages with TLS, TOFU pinning, links, history, and
bookmarks.

```bat
C:
cd \P5KIT\prebuilt\z98gem
z98gem.exe gemini://geminiprotocol.net/
```

Pass: the page text renders; Tab/Enter follows links; `Ctrl+1..9` opens links;
`Alt+Left`/`Alt+Right` go back/forward; `Ctrl+D` bookmarks; `Ctrl+S` saves the
body. On first contact, TOFU shows `new`; accept only if you trust the host.
A later fingerprint mismatch is `CHANGED` and must be blocked.

Pins live in `known_hosts.ini` beside the EXE. The shipped sample is for the
recorded `pq.test` fixture, not for the public capsule.

### z98irc - chat over TLS 1.3

Useful result: connect to an IRC server, join a channel, and use a real IRC
client UI.

Edit `profile.ini` first. Change the nick and channel to values you are allowed
to use:

```ini
server=irc.libera.chat
port=6697
nick=YOURNICK
user=YOURNICK
realname=Z98 Field Test
channel=#YOURCHANNEL
cred_file=z98irc.cred
time_state=time_state.ini
```

If your nick is registered, store SASL PLAIN:

```bat
C:
cd \P5KIT\prebuilt\z98irc
z98irc.exe --set-password YOURNICK:YOURPASSWORD
z98irc.exe
```

Pass: the status line reaches connected, the channel tab opens, joining and
messages work, and reconnect/backoff runs after a lost link. TLS 1.2-only
servers are rejected. `--forget` removes the credential.

### z98print - print text or an image through IPP

Useful result: list CUPS printers, inspect attributes, and print a real job.

```bat
C:
cd \P5KIT\prebuilt\z98print
z98print.exe --list ipp://YOUR_CUPS_HOST
z98print.exe --attrs ipp://YOUR_CUPS_HOST/printers/YOUR_PRINTER
z98print.exe --printer ipp://YOUR_CUPS_HOST/printers/YOUR_PRINTER --file sample.ps
z98print.exe --printer ipps://YOUR_CUPS_HOST/printers/YOUR_PRINTER --file sample.png
```

Pass: `--list` prints printer names; `--attrs` prints state and supported
formats; a text file prints as PostScript text; a PNG/JPEG prints as PNG,
JPEG pass-through, or PWG Raster as negotiated. The no-argument form opens the
picker.

Exit codes: 0 success, 1 job/protocol failure, 2 bad arguments, 3 transport
failure, 4 unsupported input/format. IPPS uses TOFU pins in `known_hosts.ini`;
the shipped sample is for `print.test`, not a real printer.

## 5. Resident hub test sequence

Use this when testing the full P5 integration:

1. Prepare `prebuilt\z98res` as shown above.
2. Set `[clip] clip_enabled=1`.
3. Set `[menu.0] args=--once` and copy `wall.ini`; set `folder=C:\PICS`.
4. Start `z98res.exe`.
5. Refresh wallpaper; confirm `wall.bmp` and calendar.
6. Show drop QR; open it from a phone; upload a file to `C:\INBOX`.
7. Capture screenshot; confirm `C:\OUTBOX\SHOT.BMP`.
8. Enable clipboard sharing; open the QR; paste both directions; wait for TTL.
9. Put an image in `C:\PICS\COLLECT\INBOX`; wait 5 seconds; confirm it moves to
   `COLLECT` and the wallpaper updates.
10. Try a publish menu after setting its `args=` to a real file.

Pass: the resident stays responsive, no second listener appears, the worker
exits, and the tray menu remains usable.

## 6. Build from source

Each `src\<app>` folder has emitted C/H, runtime sources, and wrapper scripts.
Use the `nocrt` wrapper for Windows 98.

OpenWatcom:

```bat
C:
cd \P5KIT\src\z98view
C:\WATCOM\OWSETENV.BAT
z98view_owc_nocrt.bat
```

The wrapper writes `logs\<wrapper>.log`. If the EXE appears in the app folder,
the build worked. If not, keep the tail of the log.

MinGW and MSVC wrappers follow the same pattern with `_mingw_` and `_msvc_`.
The `src` folders also contain the app config samples and test fixtures. Run
the built EXE from its own source folder so relative paths and config samples
are found.

## 7. Recorded tests and what is not proven

Each app has a `tests` folder for the Linux/Wine recorded gate. Those scripts
build cross-target PEs, replay fixtures, and check import gates. They are not a
Windows 98 operator workflow.

These remain live/hardware checks and are not proven by the kit alone:

- real Win98 tray, menu, timers, wallpaper, clipboard, and screenshot pixels;
- live SNTP, Gemini, IRC, CUPS/IPP, Internet Archive, Bluesky, YouTube;
- OpenWatcom/MSVC builds and real printer output;
- PQ endpoints and certificate chains outside the recorded fixtures.

## 8. Report a failure

Keep:

1. The app folder, especially the `.ini` and credential file names (not values).
2. The emitted `logs` folder if you built from source.
3. `crash.log`, but not `crash.dmp` if credentials were loaded.
4. The exact screen text.
5. The Windows version and whether it is real hardware or a VM.

Never send passwords, app passwords, refresh tokens, access keys, or
`crash.dmp` from a credential-using app.
EOF
write_crlf < "$KIT/cookbook.md" > "$KIT/cookbook.md.crlf" && mv "$KIT/cookbook.md.crlf" "$KIT/cookbook.md"

# ---- checks ----------------------------------------------------------------
echo "== checks =="
app_count="$(app_rows | wc -l | tr -d ' ')"
pre_count="$(find "$PRE" -maxdepth 2 -name '*.exe' | wc -l | tr -d ' ')"
src_count="$(find "$SRC" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
[ "$app_count" = "17" ] || fail "expected 17 apps, got $app_count"
[ "$pre_count" = "17" ] || fail "expected 17 prebuilt EXEs, got $pre_count"
[ "$src_count" = "17" ] || fail "expected 17 source app dirs, got $src_count"

# Source tree must not contain build outputs.
bad="$(find "$SRC" -type f \( -name '*.o' -o -name '*.obj' -o -name '*.exe' -o -name '*.log' -o -name '*.zip' \) -print -quit)"
[ -z "$bad" ] || fail "source kit contains build output: $bad"

# Prebuilt tree must not contain source build artifacts.
bad="$(find "$PRE" -type f \( -name '*.o' -o -name '*.obj' -o -name '*.c' -o -name '*.h' -o -name '*.log' -o -name '*.zip' \) -print -quit)"
[ -z "$bad" ] || fail "prebuilt kit contains source/build output: $bad"

echo "P5_ALL_KIT OK: 17 apps, 17 prebuilt EXEs, two trees"
echo "prebuilt: $PRE"
echo "source:   $SRC"
