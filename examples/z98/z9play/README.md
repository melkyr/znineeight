> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z9play

z9play — a **native Z98** OGG Vorbis + FLAC music player (CLI + TUI) for Linux
and Windows 9x. Decoded entirely in Z98 (no vendored decoder, no C decoder
library); playback goes through a small application-level platform audio layer.

Spec: `docs/superpowers/specs/2026-10-11-z9play-ogg-player-design.md`.
M0 plan: `docs/superpowers/plans/2026-10-11-z9play-m0-ogg-container-plan.md`.

Policy: every example local is explicitly initialized; module statics are
zero-initialized by the compiler (BSS); no `= undefined` is used.

## Building with zig1

The compiler is self-hosted. A seed build (`scripts/seed/build_from_seed.sh`)
puts `lib/` next to the `zig1` binary, and the compiler searches `<exe-dir>/lib`
automatically. When the binary lives elsewhere, pass the library directory with
`-I lib` (relative to the current directory). On Windows never use `-I /lib`:
that is the drive root, and the compiler reports `cannot find std`.

`-o <dir>` selects the output directory and is required; without it the
compiler emits nothing. Create the directory first.

### Linux

```sh
mkdir -p out
/path/to/zig1_5_clean -ffast -o out main.zig
sh out/build_target.sh
./out/prog song.ogg
```

### Windows 9x / NT

Run this from the example directory in a Command Prompt. `-osw` selects the
Windows target and emits the batch scripts.

```bat
mkdir out
z1.exe -I lib -osw -ffast -o out main.zig
cd out
build_owc_crt.bat
prog.exe song.ogg
```

`build_owc_crt.bat` (OpenWatcom, static CRT) is the verified path;
`build_target_crt.bat` is the MSVC 6 equivalent (run `VCVARS32.BAT` first);
`build_owc_nocrt.bat` / `build_target_nocrt.bat` are the no-CRT alternates; and
`build_mingw_crt.bat` is the MinGW fallback (needs `msvcrt.dll`). The output is
`out\prog.exe`.

z9play needs an input file: `z9play song.ogg` (dragging a file onto
`z9play.exe` works too). While playing it prints a live, per-second status line
(`mm:ss / mm:ss  vol N%  [####----]`). `--info`, `--dump-setup`, `--pcm`,
`--wav`, `--volume`, `--start`, `--loop`, and `--quiet` are described below.
`ui.zig` is a separate full-screen TUI root: build it the same way by passing
`ui.zig` as the entry file.

Sources: `main.zig` (entry) imports `cli.zig`, `decoder.zig`, `stream.zig`,
`ogg_stream.zig`, `player.zig`, `fmt.zig`, `flac.zig`, and the `platform/`
backends; `ui.zig` additionally drives the `Console` + `Player` contracts.
Pass only the entry file — the compiler resolves the rest.

## Status

**M0 (OGG container + Vorbis headers + `z9play --info`) — complete.**
Tasks 0–5 are done: deterministic fixtures + goldens, the no-root
`vorbis-tools` acquisition helper, the OGG container parser (`ogg.zig`), the
Vorbis id/comment parsers (`vorbis_info.zig`), and the `--info` CLI
(`cli.zig`/`main.zig`). The M0 gate `tests/tier_info.sh` is green (20/20).

**M1 (Vorbis setup header + codebooks + `z9play --dump-setup`) — complete
(Tasks 0–5, closed out).** `vorbis_setup.zig` parses the setup header (codebooks,
floors, residues, mappings, modes); `codebook.zig` builds the canonical Huffman decode
tables and VQ vectors. `z9play --dump-setup <file.ogg>` prints a fixed summary
of the setup object counts. The M1 gate `tests/tier_setup.sh` is green (21/21).

**M2 (native pure-Z98 `std_math` f64 `sqrt`/`sin`/`cos`) — complete (Tasks 0–6,
closed out).** This milestone edits the **standard library** (`sf/src/std_math.zig`),
not the example: fdlibm-port `sin`/`cos` (Cody–Waite reduction, ≤1 ULP over
`|x| ≤ ~1.65e6`, NaN beyond) and a correctly-rounded integer-seed `sqrt`; no libm,
no compiler builtins. The M2 gate `tests/tier_math.sh` is green (8/8) and
`verify_stdlib` is 285/0 (`STDLIB GATE OK`). Its Task 6 M3 amendment review found
**no amendment needed**.

**M3 (audio decode to interleaved s16 PCM) — complete (Tasks 0–6, closed out).** Window +
inverse MDCT + overlap-add (`dsp.zig`), floor1 (`floor.zig`), residue type 0/1/2
(`residue.zig`), and the packet→PCM driver (`decode.zig`), exposed as
`z9play --pcm <in.ogg> <out.wav>` (canonical 44-byte-header PCM WAV). The M3 gate
`tests/tier_decode.sh` is green (24/24): all five fixtures decode within tolerance
(`max |Δ| = 1 LSB`, RMS 0.034–0.039 LSB) and 3× deterministically vs the `oggdec`
goldens. Example-only; no compiler/seed change (the open defect D7 is worked
around in `vorbis_setup.zig`, recorded in `examples/torrent_example_defects.md`).
Its Task 6 M4 amendment review found **no amendment needed** (`decodePacket` is
already streaming-capable with caller-owned `DecoderState`; M4 drives it per
packet).

**M4 (audio output + ring buffer + Player core) — complete (Tasks 0–6, closed
out).** An application-level `AudioOut` vtable (`platform/audio.zig`) with two
backends — a hermetic WAV/null sink (`platform/audio_wavfile.zig`) and a Linux
OSS `/dev/dsp` backend (`platform/audio_oss.zig` + its C-extern PAL
`platform/audio_oss_pal.zig`) — plus the shared `Player` core and double-buffer
`RingBuffer` (`player.zig`; 176,400 B = 88,200 interleaved i16; blocking v1
loop; per-packet scratch reset). The M4 gate is `z9play --wav <in.ogg> <out.wav>`
driving the whole path into the hermetic sink; `tests/tier_audio.sh` is green
(27/27: completion + position monotonicity, canonical WAV header + payload size,
tolerance vs the M3 goldens, 3× determinism, and the OSS `OpenFailed` contract).
Example-only; no compiler/seed change (compiler defect D8 is worked around by
holding the vtables **by pointer** and assembling them at the caller — see
`examples/torrent_example_defects.md`). Its Task 6 M5 CLI-plan amendment review
found **no amendment needed** (M4's public `Player` `state`/`volume` fields and
`playerPositionMs` cover the status line, keys, volume and clean stop; the
`AudioOut` vtable and the D8 caller-owned/pointer-vtable shape carry over — M5
adds its own volume scaling, `--start` skip and `--loop` reset).

**M5 (interactive CLI playback) — complete (Tasks 0–5).** `z9play <file.ogg>
[--volume N|--start SEC|--loop|--quiet]` plays interactively: a startup metadata
line, a per-second `\r` status line (`fmt.zig`), and non-echoed keys (space
pause/resume, `+`/`-` volume ±5, `q`/Ctrl-C quit) via `platform/console_linux.zig`
(`termios`). Playback drives the M4 `Player` into the hermetic WAV sink when
`Z9PLAY_WAV_OUT` is set (else Linux OSS `/dev/dsp`). Exit codes: `0` ok / `1` arg
/ `2` open / `3` decoder / `4` audio / `5` internal. The M5 gate
`tests/tier_cli.sh` is green (23/23). Example-only; no compiler/seed change (seed
v98; no workaround was needed at M5 time — the defect numbering was reset on
2026-10-16 and the new D1 is open; see M5b below).

**M5b (console contract + complete Linux backend) — complete (Tasks 1–4).** The
app-level console abstraction is now `platform/console.zig` — the `Console`
contract (`Key = union(enum){ none, char, sigint, up, down, left, right, enter,
esc }`; the nine ops `clear`/`setCursor`/`writeStr`/`readKey`/`enterRaw`/
`leaveRaw`/`width`/`height`/`cursorShow` + `state`; `readKey_fn: fn (*void) Key`,
returning the in-band `Key.none`). The complete Linux backend
`platform/console_linux.zig` implements every op as a free function over a
caller-owned `ConsoleLinState` (termios raw mode, a persistent ESC/arrow state
machine, ANSI clear/setCursor/cursorShow, `ioctl(TIOCGWINSZ)` size), and
`main.zig` assembles the `Console` literal and drives the CLI through it
(`tests/tier_cli.sh` stays green, 23/23). The extended `tests/tier_console.sh`
asserts every op — including contiguous+split arrow decode, the exact ANSI
bytes, and `width`/`height` against a real 100×30 pty window (11/11).
Example-only; no compiler/seed change (seed v98). `readKey_fn` returns `Key`,
not `?Key`, because of compiler defect **D1** (optional-of-aggregate
function-pointer return) — see `examples/torrent_example_defects.md`; the spec §5
`Console` vtable now carries the `cursorShow_fn` extension (committed in
`075e1bf1`).

**M6 (Windows 9x default profile) — complete (Tasks 0–5).** A Win9x `waveOut`
backend (`platform/audio_win9x.zig` + its PAL) implements the M4 `AudioOut`
vtable (16-bit PCM, 44100/48000 Hz, 1/2 channels, two 500 ms buffers, blocking
write, drain/close; unsupported config/device → `ConfigUnsupported`/
`OpenFailed`), and a complete Win9x `Console` backend
(`platform/console_win9x.zig` + PAL) implements all nine ops (raw mode,
non-blocking `ReadConsoleInput` keys, Win32 output/size/cursor calls, `atexit`
restore backstop). `main.zig` selects the backends at compile time with
`@isWindows()` and an explicit Linux `else`; `Z9PLAY_WAV_OUT` still selects the
hermetic WAV sink on every platform. Ctrl-C uses **Amendment 1, Option 3**:
`enterRaw` clears `ENABLE_PROCESSED_INPUT`, so Ctrl-C arrives as a `KEY_EVENT`
with `uChar == 0x03` → `.sigint` (a clean quit with exit 0); no stdcall
`SetConsoleCtrlHandler` callback is used.

The default **`-osw` profile is Win9x (95/98/Me) no-CRT**: the emitted
`build_target.sh` mingw recipe is `-DZIG_NO_CRT -nostdlib
-Wl,-e,_mainCRTStartup ... -lkernel32 -lwinmm`, producing a single
drag-and-drop PE32 EXE that imports only **KERNEL32.dll + WINMM.dll** and no
msvcrt.dll (no CRT redistributable, no DLL bundling). `-osw nt` is the explicit
opt-in CRT/NT profile (`-DZIG_WIN_NT`, XP+ file APIs). The emitted tree also
carries `build_target_nocrt.bat` / `build_owc_nocrt.bat` (MSVC 6 / OpenWatcom
9x no-CRT defaults), `build_target_crt.bat` / `build_owc_crt.bat` (static-CRT
alternates), and the plain-name aliases; the native scripts are design-verified
with hardware verification operator-pending after the z9play milestone.

The M6 gate `tests/tier_win9x.sh` is green **14/14** under seed v101: it emits
and builds through the emitted no-CRT `build_target.sh` (not the legacy CRT
harness), asserts PE32 + real undefined-symbol check, exactly KERNEL32+WINMM
with no msvcrt, the `check_win9x_imports.sh 9x` whitelist, Wine full-playback
WAV parity vs the Linux golden (`max_delta=1`, `rms_milli=36`) and 2×
determinism, and a pty console probe
(`entered=1,raw_changed=1,restored=1`). The manual real-device path is
`demo/win9x_README.txt`. The M6 `-osw --dump-c89` md5 is
`ad9ccfd34aa2ba26c38abbcf48eedeb0` (stable 2×).

The compiler for M6 is rebuilt from seed v101 (md5
`b299b4b435e624d0ddbd2edde681cbc3`, two-hop closure OK). Defect status under
the current numbering (reset
2026-10-16; the old M0–M5 D1–D8 are all FIXED and in history): **D1** and
**D2** are **FIXED** at root cause by the 2026-10-17 parity milestone; **D3**
(conditional `@import` lazy-load gap) and **D4** (analyzer cluster) are **OPEN**;
**D5** (`extern fn` with a body silently treated as a declaration; no stdcall
definitions) is **OPEN**, and M6 works around it with the Option 3 Ctrl-C
mechanism above. See `examples/torrent_example_defects.md`.

**M7 (TUI + `std_file` directory iteration) — complete (Tasks 0–5).**
`sf/src/std_file.zig` (+ `std_file_pal.zig`) adds streaming directory iteration:
`DirEntry { name: []const u8, is_dir: bool }`, `Dir`,
`openDir(arena, path)`, `readDir(arena, *Dir) !?DirEntry`, and `closeDir(*Dir)`
on Linux (`opendir`/`readdir`/`closedir`) and Win9x
(`FindFirstFileA`/`FindNextFileA`/`FindClose`). Names are copied into the
caller arena, `.`/`..` are **not** filtered, and Linux `is_dir` falls back to
`stat` when `d_type == DT_UNKNOWN`. No compiler change: seed v101 → v102
rotates only the archive `lib/` payload (fixed point unchanged,
`b299b4b435e624d0ddbd2edde681cbc3`; v102 archive md5
`702f34d87b7e6bf401dd206d2517dbee`).

The TUI is a **separate root** `examples/z98/z9play/ui.zig` (not a `main.zig`
flag), built on the M5b `Console` contract. It uses a hard-pinned 80×25 layout:
directory pane (left), now-playing pane (right), separator/help rows, and an
in-memory playlist (`PLAYLIST_MAX = 256`). The directory pane lists dirs plus
`.ogg`/`.flac`, synthesizes `..`, and sorts dirs first then names. Keys:
`↑`/`↓` or `j`/`k` move, Enter plays a file or enters a directory/`..`, `a`
adds the selected file, `d` removes the current playlist track, `n`/`p`
next/previous playlist track, space pause/resume, `+`/`-` volume (5-step,
clamped 0–100), `q`/Ctrl-C quit (terminal restored). `tests/tier_tui.sh` is
green **40/40** under the v102 seed: 32 non-vacuous pty behavior checks, the
Win9x `-osw` PE/import gate, and a stable 2× `--dump-c89`. The TUI
`--dump-c89` md5 is `e7bc57a2a38a72cb83f51a1ce7497239`.

Win9x `-osw` emits/builds a PE32 i386 EXE importing only KERNEL32 + WINMM,
with **no msvcrt**; real Win98/Me hardware behavior remains design-verified /
**operator-pending** (not claimed). Defect status is unchanged from M6:
**D1/D2 FIXED; D3/D4/D5 OPEN**.

**M8 (optional native FLAC decoder) — Tasks 1–3 complete; docs recorded.**
`flac.zig` is a native FLAC stream/frame decoder (`fLaC` marker + metadata walk,
`STREAMINFO`, constant/verbatim/fixed/LPC subframes, partitioned Rice residuals,
wasted bits, channel decorrelation → interleaved s16 PCM; frame header CRC-8 is
verified, frame CRC-16 is not). `decoder.zig` selects Vorbis vs FLAC by the
`OggS`/`fLaC` signature and assembles the existing caller-owned `player.Decoder`
vtable; `main.zig` and `ui.zig` both route `.flac` through it. `.flac` plays via
`--wav`, the interactive CLI, and the TUI, including directories that mix
`.ogg` and `.flac`.

`tests/tier_flac.sh` is green **59 passed, 0 failed twice**: it regenerates
three `.flac` fixtures from the committed raw PCM goldens using the no-root
`tests/get_flac_tools.sh`, drives `--wav` for each, and checks **byte-exact**
output against the `flac -d` goldens (FLAC is lossless) plus **3× determinism**
by raw-PCM SHA-1. It also runs a mixed `.ogg`/`.flac` TUI session under a pty
(18/18 driver checks) and keeps `tier_cli` 23/0, `tier_tui` 40/0, and
`tier_audio` 27/0 green.

**Limits:** `--info`, `--dump-setup`, and `--pcm` remain **Vorbis-only** and
reject FLAC with exit 3; FLAC tags are not parsed (the interactive startup line
uses the path). Win9x `-osw` emits/builds a PE32 i386 EXE importing exactly
KERNEL32 + WINMM with no msvcrt and passes the import gate; real Win98/Me
hardware verification remains **operator-pending** (not claimed). Seed v102 is
unchanged (archive `702f34d87b7e6bf401dd206d2517dbee`; fixed point
`b299b4b435e624d0ddbd2edde681cbc3`). Defect status: **D1/D2 FIXED; D3/D4/D5
OPEN**. This is not a feature-complete claim; the M8 Task 5 handoff owns that.

**M9 (streaming playback) — code/tests/docs complete (Tasks 0–6).** OGG and
FLAC playback no longer read a whole track into memory. `stream.zig` provides a
64 KiB `BufferedFile` over `std_file`; `ogg_stream.zig` reads one page at a
time (max 65,307 bytes) and assembles one bounded packet (≤1 MiB), with a
256 KiB tail scan for duration; `flac.StreamFlacDecoder` reads metadata and
frames through the same buffered file; and `player.VorbisCtx` pulls packets
from the stream instead of a packet array. `main.zig` and `ui.zig` use streams
for `--info`, `--dump-setup`, `--pcm`, `--wav`, the interactive CLI, and the
TUI; `--pcm` writes the WAV header first and patches the sizes at offsets 4/40.
Media memory is bounded by the read buffer + one page + one packet + decoder
tables + the PCM ring, independent of file size. `tests/tier_stream.sh`
generates a deterministic valid ≥64 MiB OGG from the committed 2 s fixture and
passes `--info` under `ulimit -v 65536` KiB while a same-size allocation fails;
`--pcm` remains byte-exact; the prior tiers stay at info 20/0, setup 21/0, cli
23/0, tui 40/0, audio 27/0, flac 59/0. The operator's 8.2 MB track now plays
in the TUI. Seed v102 is unchanged; D1/D2 FIXED, **D3/D4/D5 OPEN**; Win98/Me
hardware verification remains **operator-pending** (not claimed).

## Files

M0 (all present; `[x]` = landed in M0):

- `[x]` `tests/get_vorbis_tools.sh` — no-root `vorbis-tools` acquisition
  (`oggenc`/`ogginfo`), private apt state/cache + `dpkg-deb -x`.
- `[x]` `tests/mkfixtures.sh` — deterministic fixture + golden generator.
- `testdata/*.ogg` — committed fixtures; `testdata/expected/*.meta` — goldens.
- `[x]` `ogg.zig` — OGG page parser + packet reassembly (Task 1) + duration
  (Task 4).
- `[x]` `vorbis_info.zig` — Vorbis id + comment header parsers (Tasks 2–3).
- `[x]` `cli.zig`, `main.zig` — `--info`/`--dump-setup`/`--help`/`--version` CLI
  (M0 Task 5; M1 Task 4).

M1 (Tasks 1–4 landed):

- `[x]` `vorbis_setup.zig` — setup-header parser (`Setup`, `Codebook`, `Floor`,
  `Residue`, `Mapping`, `Mode`; `parseSetup`).
- `[x]` `codebook.zig` — canonical Huffman decode tables + VQ vector unpack.
- `[x]` `tests/setup_test.zig` — M1 unit harness.
- `testdata/expected/*.setup` — `--dump-setup` goldens.
- `[x]` `tests/tier_setup.sh` — the M1 gate (Task 4).
- `[x]` `tests/tier_info.sh` — the M0 gate (Task 5).
- `[x]` `NOTES.md`, `README.md`.

M3 (Tasks 1–5 landed):

- `[x]` `dsp.zig` — window slope, unnormalized inverse MDCT, overlap-add.
- `[x]` `floor.zig` — floor1 decode (floor0 rejected).
- `[x]` `residue.zig` — residue type 0/1/2 decode.
- `[x]` `decode.zig` — audio packet → interleaved s16 PCM (`decodePacket` +
  caller-owned `DecoderState`).
- `[x]` `main.zig`/`cli.zig` — `--pcm <in.ogg> <out.wav>`.
- `[x]` `tests/decode_test.zig` — M3 Task 4 golden gate.
- `[x]` `tests/tier_decode.sh` — the M3 gate (Task 5).
- `testdata/expected/*.pcm` — `oggdec` golden raw s16 LE PCM.

M4 (Tasks 1–4 landed):

- `[x]` `platform/audio.zig` — `AudioError` + the blueprint §2.2 `AudioOut`
  vtable.
- `[x]` `platform/audio_wavfile.zig` — hermetic WAV/null sink (output path via
  `setOutputPath` + a `Z9PLAY_WAV_OUT` fallback).
- `[x]` `platform/audio_oss.zig` — Linux OSS `/dev/dsp` backend (best-effort;
  `OpenFailed` when the device is absent).
- `[x]` `platform/audio_oss_pal.zig` — the OSS `open`/`ioctl`/`write`/`close` C
  externs (split out: an `extern "c" fn open` cannot share a module with the
  backend's `pub fn open`).
- `[x]` `player.zig` — `Player`, `PlayerState`, `RingBuffer`, the `Decoder`
  vtable, and the M3 Vorbis backend (`vorbisCreate`/`vorbisNext`).
- `[x]` `main.zig`/`cli.zig` — `--wav <in.ogg> <out.wav>` (the Player gate path).
- `[x]` `tests/audio_test.zig`, `tests/player_test.zig`, `tests/oss_test.zig` —
  M4 unit harnesses.
- `[x]` `tests/tier_audio.sh` — the M4 gate (Task 4).

M5 (Tasks 1–4 landed):

- `[x]` `fmt.zig` — player-local integer formatter (`mmss` / `statusLine`; no
  `std.fmt.bufPrint`, no std change).
- `[x]` `platform/console_linux.zig` — Linux `termios` raw mode + non-blocking
  `readKey` (M5's 3-op shape; **M5b replaced it with the `Console` contract**,
  below).
- `[x]` `platform/console_linux_pal.zig` — the `termios`/`signal` C externs (PAL
  split, as `audio_oss_pal.zig`).
- `[x]` `cli.zig`/`main.zig` — interactive playback (`<file.ogg>` +
  `--volume`/`--start`/`--loop`/`--quiet`; keys, startup/status lines, exit
  codes `0`/`4`/`5`).
- `[x]` `tests/fmt_test.zig`, `tests/console_test.zig`, `tests/tier_console.sh` —
  M5 unit harnesses + the raw-console gate.
- `[x]` `tests/tier_cli.sh` — the M5 gate (Task 4).

M5b (Tasks 1–4 landed):

- `[x]` `platform/console.zig` — the `Console` contract (`Key` + nine ops +
  `state`; `readKey_fn: fn (*void) Key`).
- `[x]` `platform/console_linux.zig` — complete Linux backend (raw `termios`, a
  persistent ESC/arrow state machine, ANSI output, `ioctl(TIOCGWINSZ)` size)
  over a caller-owned `ConsoleLinState`.
- `[x]` `platform/console_linux_pal.zig` — `termios`/`signal`/`ioctl` C externs
  (PAL split; `Winsize` mirror).
- `[x]` `main.zig`/`cli.zig` — the CLI drives the assembled `Console` contract.
- `[x]` `tests/console_test.zig`, `tests/tier_console.sh` — the extended all-ops
  console gate (11/11).

M6 (Tasks 1–5 landed):

- `[x]` `platform/audio_win9x.zig` — Win9x waveOut backend (16-bit PCM,
  44100/48000, 1/2 channels, two 500 ms buffers, blocking write, drain/close;
  `OpenFailed`/`ConfigUnsupported`).
- `[x]` `platform/audio_win9x_pal.zig` — winmm/PAL `waveOut*` externs and the
  `WAVEFORMATEX`/`WAVEHDR` mirrors.
- `[x]` `platform/console_win9x.zig` — complete nine-op Win9x `Console` backend
  (raw mode with processed input off for Ctrl-C Option 3, non-blocking
  `ReadConsoleInput` key decode, Win32 output/size/cursor ops, `atexit`
  restore backstop).
- `[x]` `platform/console_win9x_pal.zig` — Win32 console API externs and
  `INPUT_RECORD`/`COORD`/cursor/screen-buffer mirrors.
- `[x]` `main.zig` — compile-time `@isWindows()` selection (WAV-sink env
  override first; explicit Linux `else`), with console restore on every exit
  path.
- `[x]` `tests/tier_win9x.sh` — the M6 gate (emitted default 9x no-CRT mingw
  build + import whitelist + Wine WAV parity + pty console restore; 14/14).
- `[x]` `tests/win9x_console_probe.zig` — Wine pty probe asserting
  `entered=1,raw_changed=1,restored=1`.
- `[x]` `demo/win9x_README.txt` — manual Win98 build/copy/run procedure,
  console/raw-mode caveats, Ctrl-C semantics and waveOut limits.

M7 (Tasks 1–4 landed):

- `[x]` `sf/src/std_file.zig` + `sf/src/std_file_pal.zig` — streaming
  `openDir`/`readDir`/`closeDir` + `DirEntry` (Linux POSIX; Win9x
  `FindFirstFileA`/`FindNextFileA`/`FindClose`; `DT_UNKNOWN` `stat` fallback).
- `[x]` `repro/mi_matrix/stdlib_dir_iter_xmod` + `scripts/stdlib/expected_dirs.txt`
  — the std directory-iteration fixture/pin.
- `[x]` `ui.zig` — the separate TUI root (fixed 80×25 layout, directory browser,
  now-playing pane, in-memory playlist, M5b `Console` + M4 `Player`).
- `[x]` `tests/tier_tui.sh` — the M7 gate (32 pty behavior checks + Win9x
  PE/import gate + stable `--dump-c89`; 40/40).

M8 (Tasks 1–3 landed):

- `[x]` `flac.zig` — native FLAC stream/frame decode (`STREAMINFO`, subframes,
  Rice residuals, wasted bits, channel decorrelation → interleaved s16).
- `[x]` `decoder.zig` — signature-based Vorbis/FLAC selector that assembles the
  player `Decoder` vtable.
- `[x]` `tests/flac_test.zig` — M8 decoder unit/golden harness.
- `[x]` `tests/get_flac_tools.sh` — no-root `flac` acquisition.
- `[x]` `tests/tier_flac.sh` — the M8 gate (lossless exact `--wav` output,
  3× determinism, mixed `.ogg`/`.flac` TUI, OGG regressions, Win9x import gate;
  59/0 twice).

M9 (Tasks 1–6 landed):

- `[x]` `stream.zig` — bounded `BufferedFile` (64 KiB) over `std_file`
  (`open`/`read`/`readByte`/`seek`/`tell`/`size`/`close`; no `readAll`).
- `[x]` `ogg_stream.zig` — incremental OGG pages/packets (65,536-byte page
  buffer, ≤1 MiB packet) + bounded 256 KiB tail-granule scan.
- `[x]` `flac.zig` — `StreamFlacDecoder` (`openStream`/`decodeStream`/
  `closeStream`); the byte-slice decoder stays as the unit-test oracle.
- `[x]` `player.zig` — `VorbisCtx` pulls packets from `*OggStream`.
- `[x]` `main.zig`/`ui.zig` — all modes stream; `ui.zig` replaces the 4 MiB
  file arena with bounded stream/page/packet buffers.
- `[x]` `tests/stream_test.zig`, `tests/ogg_stream_test.zig` — streaming unit
  gates (>4 MiB file, packet equality vs `reassemble`, tail-granule equality).
- `[x]` `tests/make_large_ogg.py` — deterministic valid ≥64 MiB OGG generator
  from a committed fixture (no third-party OGG library).
- `[x]` `tests/tier_stream.sh` — the M9 gate (large OGG `--info` under
  `ulimit -v 65536`, same-size allocation negative, exact `--pcm` pin, optional
  operator track, existing tiers).

## Build and Run

The Linux tiers and the Win9x tier both use the seed v102 compiler built from
`release/seed/zig1-seed.tgz` (archive md5
`702f34d87b7e6bf401dd206d2517dbee`; binary/fixed point
`b299b4b435e624d0ddbd2edde681cbc3`; two-hop closure `hop1 == hop2`). Seed v102
is the v101 payload plus the M7 `std_file` directory-iteration change in
`lib/`; the compiler fixed point is unchanged. It carries the Win9x no-CRT
runtime and the default `-osw` profile; the Linux `-fsafe` recipe is unchanged.

```bash
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/z9play_seed
mkdir -p /tmp/z9play_out
timeout 120 /tmp/z9play_seed/zig1_5_clean -fsafe -o /tmp/z9play_out \
    examples/z98/z9play/main.zig
sh /tmp/z9play_out/build_target.sh linux /tmp/z9play_out/prog
/tmp/z9play_out/prog --info examples/z98/z9play/testdata/tagged_unicode.ogg
/tmp/z9play_out/prog --dump-setup examples/z98/z9play/testdata/tagged_unicode.ogg
/tmp/z9play_out/prog --pcm examples/z98/z9play/testdata/sine_stereo_44100.ogg /tmp/out.wav
/tmp/z9play_out/prog --wav examples/z98/z9play/testdata/sine_stereo_44100.ogg /tmp/player.wav
Z9PLAY_WAV_OUT=/tmp/play.wav \
    /tmp/z9play_out/prog examples/z98/z9play/testdata/sine_stereo_44100.ogg
```

### TUI (M7)

`ui.zig` is a separate root; build and run it from a music directory:

```bash
mkdir -p /tmp/z9play_tui
timeout 120 /tmp/z9play_seed/zig1_5_clean -fsafe -o /tmp/z9play_tui \
    examples/z98/z9play/ui.zig
sh /tmp/z9play_tui/build_target.sh linux /tmp/z9play_tui/z9play-tui
cd /path/to/music && /tmp/z9play_tui/z9play-tui
```

The screen is pinned to 80×25 (the Win9x `dwSize`/`srWindow` distinction cannot
move the panes). Keys: `↑`/`↓` or `j`/`k` move, Enter play/navigate, `a` add,
`d` remove current, `n`/`p` next/previous, space pause/resume, `+`/`-` volume,
`q`/Ctrl-C quit. Set `Z9PLAY_WAV_OUT=<file>` to send playback to the hermetic
WAV sink instead of OSS. The M7 gate:

```bash
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_tui.sh
# == tier_tui summary: 40 passed, 0 failed ==
```

### FLAC (M8)

`.flac` playback is selected by signature in `decoder.zig` and works through
`--wav`, the interactive CLI, and the TUI (mixed `.ogg`/`.flac` directories).
The gate regenerates its fixtures from the committed raw PCM goldens with
`tests/get_flac_tools.sh` (the `.flac` fixtures themselves are not committed):

```bash
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_flac.sh
# == tier_flac summary: 59 passed, 0 failed ==
```

FLAC is lossless, so `--wav` output is byte-exact against the `flac -d` goldens
and deterministic 3×. The M0–M3 request modes are **Vorbis-only**:
`--info`/`--dump-setup`/`--pcm` reject a FLAC input with exit 3. FLAC tags are
not parsed.

`--info <file.ogg>` prints a fixed `key=value` block matching the golden
`testdata/expected/*.meta`:

```
channels=2
sample_rate=44100
duration_s=1.000
TITLE=Café déjà vu
ARTIST=Naïve 日本
ALBUM=Ünïcodé
```

`TITLE`/`ARTIST`/`ALBUM` are printed only when the stream carries them (raw
UTF-8 bytes). Exit codes: `0` ok, `1` arguments, `2` open, `3` decoder
(malformed/non-Vorbis); `--help`/`--version` exit `0`.

`--dump-setup <file.ogg>` parses the setup header and prints exactly one fixed,
LF-terminated summary line matching the golden `testdata/expected/*.setup`:

```
codebooks=38 floors=2 residues=2 mappings=2 modes=2
```

The counts are the parsed header-object list lengths. Exit codes mirror
`--info` (`0`/`1`/`2`/`3`).

`--pcm <in.ogg> <out.wav>` (`M3`; streamed since M9) decodes packets
incrementally and writes a canonical 44-byte-header PCM WAV (16-bit, the
fixture's channels/sample-rate) whose `data`
payload is the decoded interleaved s16 LE frames, trimmed to the stream granule
so it lines up with the `oggdec` golden `testdata/expected/*.pcm`. Exit codes:
`0` ok, `1` arguments (incl. a missing output path), `2` open, `3` decoder
(malformed container/header/packet, or floor-0/unsupported).

`--wav <in.ogg> <out.wav>` (`M4`) drives the whole player path — decode → the
double-buffer PCM ring (`player.zig`) → the `AudioOut` vtable — into the
hermetic WAV sink (`platform/audio_wavfile.zig`); no audio device is touched. It
writes the same canonical 44-byte-header PCM WAV as `--pcm` (same granule trim)
and prints a `wav: decoding <file>` line, periodic `wav: pos <mm:ss> frames=<n>`
lines (every 10 s on long decodes), and a final
`wav: ended frames=<n> pos_ms=<n> monotonic=<0|1>` line (the Player reached
`ended` cleanly and `playerPositionMs` never went backwards). It
is the M4 gate subcommand; the Linux OSS `/dev/dsp` backend is best-effort and
device-dependent. Exit codes mirror `--info`/`--pcm` (`0`/`1`/`2`/`3`).

`z9play <file.ogg> [--volume N|--start SEC|--loop|--quiet]` (`M5`) plays
interactively. It prints a startup metadata line

```
z9play: <title-or-path>  <mm:ss>  <ch>ch <rate>Hz
```

and, unless `--quiet`, a per-second `\r` status line from `fmt.statusLine`:

```
00:42 / 03:15  vol  80%  [########------------]
```

Keys: **space** pause/resume, **`+`**/**`-`** volume ±5, **`q`**/Ctrl-C quit. On
exit it prints `Stopped at mm:ss.`. `--volume N` is a percentage (`0..100`,
default `80`); `--start SEC` skips to integer second `SEC` before playing (the
seek decodes and discards, so it is block-granular, ≤0.5 s); `--loop` repeats
until quit. Playback drives the M4 `Player` into the hermetic WAV sink when
`Z9PLAY_WAV_OUT=<file>` is set (all platforms); otherwise `@isWindows()` selects
the Win9x waveOut backend, else the Linux OSS `/dev/dsp` backend. Exit
codes: `0` ok, `1` arguments, `2` open, `3` decoder, `4` audio, `5` internal.
The M0–M4 request modes (`--info`/`--dump-setup`/`--pcm`/`--wav`) are unchanged.

### Streaming (M9)

All playback and request modes read the file incrementally; no mode allocates or
reads an entire track. The flag names and output formats are unchanged:
`--info` streams the three headers and reads the last-page granule with a
bounded tail scan; `--dump-setup` streams headers only; `--pcm` writes the
44-byte WAV header first, writes PCM per packet, then patches the RIFF/data
sizes at offsets 4 and 40. The TUI uses the same streaming path.

```bash
python3 examples/z98/z9play/tests/make_large_ogg.py \
    examples/z98/z9play/testdata/sine_stereo_44100.ogg /tmp/large.ogg --size 64M
# size=67109323 ... frames=883148168 ... duration_s=20026.035

( ulimit -v 65536; /tmp/z9play_out/prog --info /tmp/large.ogg )
# channels=2
# sample_rate=44100
# duration_s=20026.035

ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_stream.sh
# == tier_stream summary: 20 passed, 0 failed ==
```

`ulimit -v 65536` is 64 MiB: the streaming binary's static arenas are 40.24 MiB
(42,191,504 bytes) and its stream buffers are bounded (64 KiB read + 64 KiB page
+ 1 MiB packet + 256 KiB tail), so it runs; a buffer the size of the ≥64 MiB generated file
cannot be allocated under the same limit. `make_large_ogg.py` is deterministic
and uses only the Python standard library (no third-party OGG library). Its
granules are sample-accurate: Vorbis block-size accounting reproduces the
committed fixture's libvorbis-written page granules exactly, and the gate's
duration assertion uses the independent libvorbis frame counts (1 block =
88,200, +89,216 per additional block) rather than the generator's own duration
line. Set
`Z9PLAY_LARGE_OGG=/path/to/real.ogg` to add the same `--info` check on the
operator's track; that file is never committed.

### Windows 9x (M6)

The default `-osw` profile is Win9x (95/98/Me) no-CRT. Rebuild seed v102 from
`release/seed/zig1-seed.tgz` (archive md5
`702f34d87b7e6bf401dd206d2517dbee`; fixed point
`b299b4b435e624d0ddbd2edde681cbc3`) and emit both roots with `-fsafe -osw`.
`-fsafe` matches the Linux/gate recipes; `-osw` (no `nt`) selects the 9x no-CRT
profile. The emitted mingw recipe produces a single PE32 i386 console EXE; no
msvcrt.dll and no CRT redistributable.

CLI (`main.zig` → `z9play.exe`):

```bash
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/z9play_seed
mkdir -p /tmp/z9play_win9x_build /tmp/z9play_win9x_tui
/tmp/z9play_seed/zig1_5_clean -fsafe -osw -o /tmp/z9play_win9x_build \
    examples/z98/z9play/main.zig
sh /tmp/z9play_win9x_build/build_target.sh mingw \
    /tmp/z9play_win9x_build/z9play.exe
```

TUI (`ui.zig` → `z9play-console.exe`, fixed 80×25):

```bash
/tmp/z9play_seed/zig1_5_clean -fsafe -osw -o /tmp/z9play_win9x_tui \
    examples/z98/z9play/ui.zig
sh /tmp/z9play_win9x_tui/build_target.sh mingw \
    /tmp/z9play_win9x_tui/z9play-console.exe
```

Import check (expected: PE32 i386, exactly KERNEL32 + WINMM, no msvcrt):

```bash
bash scripts/win32_cross/check_win9x_imports.sh \
    /tmp/z9play_win9x_build/z9play.exe 9x
```

Copy the EXE plus `.ogg`/`.flac` files to the Win98 box (nothing else) and run
`z9play.exe song.ogg` (or the TUI exe) from an MS-DOS Prompt. `-osw nt` is the
explicit opt-in CRT/NT profile (XP+ file APIs), not the Win9x default. Native
`build_target_nocrt.bat` (MSVC 6) / `build_owc_nocrt.bat` (OpenWatcom) are
emitted no-CRT scripts; `build_target_crt.bat` / `build_owc_crt.bat` are
static-CRT alternates. They are design-verified, hardware pending. The full
manual procedure (copy/run, console behavior, Ctrl-C Option 3, raw-mode
restore/recovery, waveOut limits) is `demo/win9x_README.txt`. Real Win98/Me
hardware verification remains **operator-pending** (not claimed).

```bash
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_win9x.sh
# == tier_win9x summary: 14 passed, 0 failed, 0 skipped ==
```

The M9 streaming gate (it also runs the existing tiers) and the individual
Linux gates:

```bash
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_stream.sh
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_info.sh
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_setup.sh
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_decode.sh
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_audio.sh
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_cli.sh
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_tui.sh
ZIG=/tmp/z9play_seed/zig1_5_clean sh examples/z98/z9play/tests/tier_flac.sh
```

## Fixtures

Generated once and committed (`testdata/`), not regenerated by the suite:

| fixture | channels | rate | duration | tags |
|:--|:--|:--|:--|:--|
| `sine_mono_44100.ogg` | 1 | 44100 | 1.0 s | — |
| `sine_stereo_44100.ogg` | 2 | 44100 | 2.0 s | — |
| `sine_stereo_48000.ogg` | 2 | 48000 | 1.0 s | — |
| `tagged_unicode.ogg` | 2 | 44100 | 1.0 s | TITLE/ARTIST/ALBUM (UTF-8) |
| `short.ogg` | 1 | 44100 | 0.3 s | — |

Regenerate (deliberate, manual): `sh tests/mkfixtures.sh`. See `NOTES.md` for
the golden `.meta` format and the determinism contract.

## Notes

`NOTES.md` holds the build recipe, the `--dump-c89` md5, the golden formats, and
the milestone log. The **M2 T1C current** Linux-default pins (corrected f64
rounding; fixed point `21c957730d268f1e7883176fa5413b65`, seed v104) are
`main.zig` `47f1691c8d1f5041e4bd7208e50ed65d` and `ui.zig`
`7395dad777efe7fb8417fc1e57d64235`; they supersede the M9-era values
`23f9b5ec0f8e69fe48e9b5598719ced7` and
`76d0fc83121892118089b10c6b66bb41` (seed v102, archive md5
`702f34d87b7e6bf401dd206d2517dbee`; fixed point then
`b299b4b435e624d0ddbd2edde681cbc3`), which superseded the M8-era values
`e56af7916edd199e796f3ef11d5e49c4` and `22676fd997471df1c4c3a3f04397121d`. The
T1C `-osw --dump-c89` values are `main.zig`
`92b9ae90148e037f8e3a0ead6ef30538` and `ui.zig`
`cbe3cfa6bb70d1b0b2161a37a4fdf400` (supersede the M9 `-osw` values
`6cd349b5fae0b6a703d27424ddfb70f2` / `294e3fde8819e638556d07cddc385301`).
The M6 `-osw` value
`ad9ccfd34aa2ba26c38abbcf48eedeb0` is historical M6/seed v101 and is **not a
current pin**. The prior Linux `--dump-c89` value
was `4c9f760ae825d7fcf91cbf7a2500a4a4` (M5b; prior M5
`0a60a27846476a73d2fac8e183d52d48`, M4
`d695bf99dadb7f6dbbc0f2a94bb42f43`, M3
`a5f208b5c8034e9c9f2be9c6800913f4`, M2 `88ad559ce5e4a3dae6f11a0c52b35792`,
M1 `344c26ed89dd0830443fa5e16b870ec0`,
M0 `--info`-only `ba86cbe8b2229667f4c8084a0b0e75da`).

## Z98 idioms

The sources stay inside the Z98 subset (free functions only, no generics or
`@Type`). Iteration uses `for (slice) |item|` / `for (0..n) |i|` captures,
including `|*item|` for in-place writes; dispatch uses `switch` with an explicit
`else`; cleanup uses `defer`/`errdefer`; early exits use labeled blocks/loops;
and optionals use `if (opt) |v|` / `while (opt) |v|` captures. These are
syntactic idioms only: behaviour and outputs are unchanged, including the T5/T7
syntax changes in `dsp.zig`, `decode.zig`, `flac.zig`, and `residue.zig`.
