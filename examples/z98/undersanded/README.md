> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# UNDERSANDED — M1 platform · M2 console fight · M3 sim/replay/tooling · M4 dock loop · M10.1 UX feedback

Two no-CRT Win9x executables built from one source tree (spec §26/§32/§33),
plus a **native Linux gate runner**. All are Z98 → C89 images; the Win9x pair
links through `i686-w64-mingw32-gcc` as PE32 and imports only
GDI32/KERNEL32/USER32, passing `check_win9x_imports.sh <exe> 9x`.

| Binary | Subsystem | Entry | Presentation |
| :--- | :--- | :--- | :--- |
| `under.exe` | `WINDOWS_GUI` | `main.zig` | **M9 playable window**: one `std_gfx` window (80×30 cells); dock/map/node/journal/help are cell screens, the fight is the 640×480 px art frame |
| `undtool.exe` | `WINDOWS_CUI` | `main_console.zig` | **M4 playable console**: dock-first expedition navigation, `std_io` text frames + stdin keys, no window |
| `undtool.nix` | Linux ELF | `undtool_native.zig` | tooling and `--play`/`--fight`: `--sim`, `--replay`, `--test-rules`, `--dump-grid`, `--dump-defs` |

`undtool.exe` with no arguments starts at the **dock** and runs the M4
expedition loop (`D`epart → map → zone → node → hunt/rest/surface). Fights use
the M2 keys (`S`/`R`/`E`/`F`, with the rare/named subdue modal on
`A`/`F`/`Esc`). A successful subdue shows the explicit `[C]ontinue` intro,
then settlement uses `[1] Release` or `[2] Sell` (never `R`/`S`). Every field
action leaves a one-line status: the terminal prints it after the frame and the
window renders it on cell row 29; it is cleared at the next key. `under.exe`
runs the same boot/nav state machines in one window: first-run lore, the start
menu and the save-error screen all render, and the dock/map/node/journal/help
stay cell-rendered while a live fight (or its subdue modal) presents the art
frame. `app.zig` owns the shared init/probe path and routes the console entry
to `nav.zig`.

Two optional console flags select a play mode directly (they never touch the
M1 sample/probe path):

* `--play` — dock-first expedition navigation, the same loop as the no-argument
  console (available in `undtool.exe` and the native `undtool.nix`).
* `--fight` — the M2 one-off fight with the 1–5 creature chooser.

Both flags are exclusive: combining them with each other or with any tool flag
(`--sim`, `--replay`, `--test-rules`, `--dump-grid`, `--dump-defs`, `--screen`,
`--creature`, `--seed`, `--hull`) exits 2. There is no runtime `--headless` flag: the GUI
mode is selected at build/link time (Ruling A), because Z98 has no
program-level `-D` build option.

`undtool.exe` (and native `undtool.nix --play`) starts directly at the dock and
skips the lore/menu boot. This boot skip is **test-only**: `under.exe` is the
real game and always runs the shared boot flow. Record it as a test affordance;
do not add console boot.

## Console play (dock, map, node)

| Screen | Keys |
| :--- | :--- |
| Dock | `R`efine / `U`pgrade / `C`raft / `B`uy / `E`quipment open their sub-menus; `T` Rest (safe, one phase); `D`epart → map; `Q`uit; `[?] Help`; `[J]ournal` |
| Map | `1`–`8` travel to Z1–Z8; `9` boss route (refused while locked); `Esc` back to dock; `[?] Help`; `[J]ournal` |
| Node | `H`unt; `R`est; `S`urface (return to dock); `[?] Help`; `[J]ournal` |
| Pending Subdue | `[C]ontinue` → settlement; `[1] Release` or `[2] Sell`, then back to the node |

`[?] Help` opens the page-appropriate manual (pages 1–9) on every screen;
`[J]ournal` opens the journal on dock/field screens when a save is active. `Q`
quits only at the dock. EOF on stdin quits anywhere (including from a fight),
so a no-input run exits cleanly with status 0.

## Window play (`under.exe`)

`under.exe` opens one `std_gfx` window titled `UNDERSANDED` for the whole
session. It keeps the same boot flow as the console (lore → menu → save error)
and the same navigation keys:

| Screen | Presentation | Keys |
| :--- | :--- | :--- |
| Boot (lore/menu/save error) | 80×30 cells | `Enter`/`[C]ontinue`/`[N]ew`/`[F]resh`/`[B]ackup`/`[Q]uit`, `?` help |
| Dock/map/node/journal/help | 80×30 cells | same as console play |
| Fight | 640×480 art frame | `S`/`R`/`E`/`F` (or click the four buttons), `?` help |

The one-action status line renders on cell row 29 for cell-screen views; live
art notices go through `render_art.drawNotice` in the 640×480 fight log.
The pixel tier is attached once after content boot (`gfxPxAttach`). If attach
fails (including a depth below 16bpp) the session stays in all-cell mode and the
reason is logged once to `errors.log`; an art frame that loses its surface is
restored and fully repainted, and only a failed restore falls back to cells.

The hybrid presentation runs on the shared substrate: the cell fallback paints
a retained `std_cell.Surface` through `gfxPresentCells` (full client clear on
layer/size/theme/restore/fallback invalidation, per-cell diff otherwise), and
the attached pixel surface renders art/pages through the shared `std_gfx_px`
presenter with explicit per-region damage (`gfxPxDamage`) and full restore
repaint. Switching between the cell and attached pixel layers forces full
invalidation of the target layer before painting; the two layers are never
alpha-composed simultaneously. Presenter reporting (name/fallback/stats)
follows the layer that actually presented: the cell presenter APIs when the
cell path presented (including the non-8x16 target cell fallback with an
attached pixel handle) or no attached pixel path presented, and the attached
pixel APIs only when the pixel path presented. `--present-bench --verify`
likewise follows the actual presented path: the cell grid hash against the
cell-path expected constants when the cell path presented (even with an
attached pixel handle), or the attached pixel surface hash against the
pixel-path constants when the pixel path presented; pixel-only damage and
full-repaint checks run only on the actual pixel path.
Mouse clicks are translated
only in the live fight: the four exported button rects synthesize the same
`S`/`R`/`E`/`F` key. Rendering never initialises RNG or advances game phases.

`under.exe --perf` samples each rendered frame with the high-resolution timer
and appends exactly one summary line to `errors.log` in the writable data dir on
exit:

```
perf frames=N p50=Xms p95=Yms p99=Zms
```

Frame timings are diagnostics only, never a gate. `--perf` is a `under.exe`
flag; console tool flags are routed by `undtool.exe` before this loop.

`under.exe --present-bench --windowed --mode legacy|shared --scenario
cell_typing|cell_full|all --frames N [--verify]` drives the production
`frame_gfx.sceneDraw` path and emits schema-v2 `PRESENT_METRIC` rows with
presenter/fallback from the shared cell/pixel presenter APIs. A non-empty
`PRESENT_HARDWARE` sets the reported `hardware=` id (copied into stable
bounded storage, 128-byte cap); unset or empty keeps `hardware=unspecified`.
Setting `Z98_UNDER_DIAG=1` enables diagnostic-only boot/bench markers and an
in-process Win32 SEH crash logger (pure kernel32 APIs, no CRT/heap/threads; no
marker/crash file or extra output when unset). The marker helper lives in
`under_diag.zig`: each marker appends one line to `under_boot.txt` in the
current working directory through an append-mode open with a bounded static
arena, flushes it, and closes it, preserving stage history across markers.
Fine-grained markers cover `sceneDraw` (`scene_entry`,
`scene_after_px_restore`, `scene_after_nav_draw_screen`,
`scene_after_layer_begin`, `scene_before_paint_cell`,
`scene_after_paint_cell`, plus pixel art/page checkpoints) and
`cell_layer.paint` (`cell_paint_after_prepare`,
`cell_paint_before_begin_full`, `cell_begin_full_after_gfx_begin_frame`,
`cell_begin_full_after_gfx_clear`,
`cell_begin_full_after_invalidate_all`, `cell_paint_after_paint_screen`,
`cell_paint_before_present_cells`, `cell_present_ok`/`cell_present_fail`,
`cell_paint_after_present_cells`). `under.exe` installs the SEH logger at the
start of `main()` (`installCrashDiag`): it sets `SEM_NOGPFAULTERRORBOX` and
registers a `stdcall` unhandled-exception filter; each app diagnostic marker
re-arms it via `app.underDiagMarker` so it is active again immediately before
`sceneDraw` despite DDraw/CRT/driver overwrites. The filter writes
`under_crash.txt` in the current working directory (`exception`, `address`,
`eip`, `esp`, `ebp`, `eflags`, `eax`..`edi`, `module_base`, `module_offset`,
`module`, up to eight stack dwords when `VirtualQuery` confirms a committed
readable ESP region, and bounded EBP frame-chain lines `bt0`..`bt7` with `base`,
`off`, and `module` resolved via `VirtualQuery` + `GetModuleFileNameA`) and
terminates the process to avoid a modal hang. Dr Watson is not required for
this diagnostic path; package scripts/docs will make Dr Watson optional. Target
validation remains pending.

### Self-debugger launcher (`w_sfdbg.exe`)

`w_sfdbg.zig` is a standalone no-CRT Windows console self-debugger launcher
built with `scripts/win32_cross/cross_nocrt.sh` (`-osw`; KERNEL32 only, no CRT,
extra DLL, heap, or threads). It is a non-D3D7 diagnostic tool only; the target
path has not yet been validated.

Usage:

```sh
w_sfdbg.exe [<target.exe>] [target args...]
# no explicit target: launches under.exe beside w_sfdbg.exe; args pass through
w_sfdbg.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify
```

Build:

```sh
ROOT="$PWD" DUMP_TARGET="-osw" \
  bash scripts/win32_cross/cross_nocrt.sh \
    <zig1> examples/z98/undersanded/w_sfdbg.zig <workdir> <out>/w_sfdbg.exe
```

The debugger opens `sfdbg.log` (truncate/write, bounded local arena, flushed
and closed cleanly) in the current working directory. Log fields:
`target=...`, `command=...`, `process pid=<u32> base=0x%08x`, `dll base=0x%08x`
/ `unload base=0x...`, `exception first=<0|1> code=0x%08x addr=0x%08x`,
registers (`eip=... esp=... ebp=... eflags=... eax=... ebx=... ecx=... edx=...
esi=... edi=...`), up to eight stack dwords (`stack=0x... ...`), up to eight
EBP frame return addresses (`bt0=0x...`..`bt7=0x...` with nearest exe/DLL
`base=`/`off=`), faulting address resolution (`fault addr=... base=... off=...`),
`loader_breakpoint` for the initial first-chance breakpoint (continued once),
`debug_string len=...`, thread/event lines, `terminated_after_exception=1`
after a subsequent non-benign exception terminates the target, and
`exit code=<u32>`. The final stdout line is
`w_sfdbg: log=sfdbg.log exit=<code>`.

## Skeleton behaviour

1. `std_os.initArgs(argc, argv)`.
2. Resolve the exe dir (`paths.resolveDataDir`) and probe writability
   (`paths.probeWritable`). Mutable output goes to `paths.dataDirOrFallback`
   (the exe dir when writable, else `C:\WINDOWS\TEMP\UNDERSAN\`).
3. Install the trap handler with `std.debug.setTrapHandler` and a
   **pre-allocated** backtrace buffer (no allocation inside the handler). On a
   fatal trap it writes `crash.dmp` (`writeCoreDump`) and `crash.log`
   (backtrace) beside the writable data and prints one line to stderr.
4. Read `sample.txt` from the exe dir (installed content, spec §32).
5. Write `probe_out.txt` into the writable dir with the sample bytes.
6. GUI entry (`under.exe`) runs the playable window loop (cell boot/nav plus
   the art fight); console entry (`undtool.exe`) runs the playable dock loop.
7. Exit 0.

`undtool.exe` first prints the M1 diagnostics (resolved paths,
writability/fallback, surface line, sample bytes), then runs the playable dock
loop. EOF on stdin (including a no-input run) terminates cleanly and exits 0.
The `--play` and `--fight` console flags bypass the M1 sample/probe path.

## Linux support

The console entry `main_console.zig` is Windows-only: it links `std_gfx` →
`std_gfx_pal` → `#include <windows.h>`. A Linux-compatible gate runner is
provided in `undtool_native.zig` — a gfx-free root that forwards to
`undtool.run`, so `--sim`, `--replay`, `--test-rules`, `--dump-grid`,
`--dump-defs`, `--play` and `--fight` behave exactly as in `undtool.exe`. This is the authoritative CI
path for the logic/sim gates (spec §26 test model); the Windows binaries remain
the shipped artifacts.

This example therefore has two separate tool roots: `undtool_native.zig` for
Linux and `main_console.zig` for Windows (they call different console APIs; the
native root uses `--play` for the gfx-free console loop).

### Linux

```sh
mkdir -p out/native
/path/to/zig1_5_clean -fsafe -W -osl --output-dir out/native \
  examples/z98/undersanded/undtool_native.zig
sh out/native/build_target.sh linux out/native/undtool.nix
./out/native/undtool.nix --test-rules    # rules_ok=100
./out/native/undtool.nix --dump-defs examples/z98/undersanded/data.z98
./out/native/undtool.nix --play          # dock-first console loop
./out/native/undtool.nix --fight         # M2 creature chooser
```

`build.sh` emits this runner automatically (`out/native/undtool.nix`) next to
the two cross-built exes.

## Build

The compiler resolves `lib/` from a sibling directory, so sync the std modules
first if the compiler lives outside the tree:

```sh
cp sf/src/std_*.zig /tmp/zig1-m1/lib/
ZIG=/tmp/zig1-m1/zig1_5_clean sh examples/z98/undersanded/build.sh
```

Run from the repo root (the script resolves it itself). Defaults: compiler
`/tmp/zig1-m1/zig1_5_clean`, output `examples/z98/undersanded/out`. Env
overrides: `ZIG`, `OUT`.

The script runs `-fsafe -W` (warnings as errors) dumps for both entries, then
links:

* `under.exe` — `DUMP_TARGET=-osw`, `EXTRA_LIBS="-luser32 -lgdi32"`,
  `EXTRA_LDFLAGS="-Wl,--subsystem,windows"`.
* `undtool.exe` — `DUMP_TARGET=-osw`, console subsystem (no `--subsystem`
  override). The same GDI32/USER32 libs are linked because the cell surface is
  part of the image even in memory mode.
* `out/native/undtool.nix` — `-osl` emit + `build_target.sh linux` link of
  `undtool_native.zig` (no Windows headers; native gate runner).

`tests/fixtures/sample.txt` is copied to the output dir next to both exes.

## Outputs

* `out/under.exe`, `out/undtool.exe`, `out/sample.txt`
* `out/native/undtool.nix` — native Linux gate runner (not shipped)
* `out/probe_out.txt` — written at run time (exact bytes of `sample.txt`)
* `out/build_gui.log`, `out/build_cui.log`, `out/build_native.log`,
  `out/link_native.log`, `out/warn_*.log`
