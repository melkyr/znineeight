# P5 Post-M4D OWC/UI Repair — Final Review Evidence

Date: 2026-12-12
Branch: `p5/postm4d-owc-ui`
Base: `c649abd9`
Evidence head: `c649abd9` plus the Task 16 docs/kit-generator commit

## Status

Task 16 local gates are green. The independent whole-branch final review is
**pending**; the controller runs it after the Task 16 commit. This document
records evidence and does **not** claim a final-review verdict.

No Critical or Important finding was worked in Task 16. Deferred minors are
listed below. No push, no hardware PASS.

## Seed

- Seed: **v177**
- Fixed point: `0e78817e97d520355ea13406a38c5637`
- Inventory: 112 std files / 111 `std_*.zig` / 17 re-exports / by-path 94
  (82 public/core + 11 PAL + 1 data)
- Fixture pin: **446 dirs** (`stdlib_owc_literal_xmod`,
  `stdlib_owc_nameblob_xmod` added)
- Archive `release/seed/zig1-seed.tgz` md5
  `e27b9e09b25b351d4692dbf3040edfa5`
- Win9x zip `release/seed/zig1_seed_w9.zip` md5
  `5f058ef8ddaa27d90faa95e027e20a30`
- `lib/manifest.md5` `fde259c930ee46e8431bd7f9558afa9e` (112 std files)

Seed rotation evidence is in the Task 10 report and tech doc §9.27. Task 16 did
not change `sf/src`, the seed archive, or the seed inventory.

## Regenerated all-milestones kit

Command:

```sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean sh scripts/win32_cross/prepare_p5_all_kit.sh
```

Output: git-ignored `lin_bin/p5_all_kit/`; nothing under it is committed.

| Check | Result |
|---|---|
| `manifest.txt` data rows | 17 apps |
| Prebuilt MinGW no-CRT PE32 EXEs | 17/17 present; `file` reports PE32 i386 |
| Source app dirs | 17 |
| App-specific wrappers | **102** = 96 M4-style + 6 z98time M2-style |
| Source tree outputs | source-only; no `.o`/`.obj`/`.exe`/`.log`/`.zip` |
| Prebuilt tree leakage | no `.o`/`.obj`/`.c`/`.h`/`.log`/`.zip` |
| Top-level seed label | v177 |

The six z98time wrappers are
`z98time_<toolchain>_console_<crt>.bat|sh`; the other 16 apps use
`<app>_<toolchain>_<crt>.bat|sh`. OWC `logs\*_00.txt` and
`logs\*_<tu>.err` files are build evidence, not shippable artifacts.

## Generated-C OWC gate

Fresh `-osw --dump-c89` emission of all 17 apps:

```sh
bash scripts/compiler/check_owc_generated_c.sh \
  /tmp/p5post_owc_ui/zig1_5_clean --out /tmp/p5post_task16_owc --limit 65535
# OWC GENERATED-C GATE OK (17 apps, 10 shell headers, literal limit 65535)
```

Evidence:

- 17/17 app dumps clean (708 `.c` + 744 `.h` = 1452 files).
- C string literals: `OK (1452 files, limit 65535)` and the stricter emitter
  bound `OK (1452 files, limit 4096)`.
- Shell header order: 10/10 app headers place `#include <shellapi.h>` on line 8
  before the hand `Shell_NotifyIconA` prototype on line 11; fixture
  `SHELLAPI ORDER CHECK OK`.
- The regenerated kit source itself also passes both literal limits
  (`OK (1452 files)` at 65535 and 4096) and the 10-header order scan.
- Local MinGW C89 compile of the regenerated kit source:
  **708 translation units, 17/17 apps, 0 failures**.
- `scripts/check_emit_support.sh`: **9/9** support files byte-identical.

Actual `wcc386`/`wlink` OWC compile/run remains operator-only; OWC is not
installed locally.

## Import gates

`scripts/win32_cross/check_win9x_imports.sh <exe> 9x` over every regenerated
prebuilt EXE: **17/17 PASS**, no unknown DLL and no unknown 9x import.

## App tiers (fresh v177 compiler)

| Tier | Result |
|---|---|
| `tier_common.sh` | 6 passed, 0 failed — PASS |
| `tier_ui_gfx.sh` | 13 passed, 0 failed — PASS |
| `tier_gem.sh` | 27 passed, 0 failed — PASS |
| `tier_irc.sh` | 29 passed, 0 failed — PASS |
| `tier_print.sh` | 49 passed, 0 failed — PASS |
| `tier_m1_std.sh` (Undersanded) | 51 passed, 0 failed, 0 skips — PASS |
| `tier_m4_loop.sh` (Undersanded) | 47 passed, 0 failed, 1 evidence skip — PASS |
| `tier_edit_gui.sh` (z9edit) | 69 passed, 0 failed — PASS |

Resolution matrix evidence: the live window pump asserts 640x480, 800x600, and
1024x768 fit/clamp/no-clip; Undersanded reports per-case PASS for
`exact640x480`, `g800x600`, and `g1024x768` with no unpainted remainder.

## Corpus and compiler gates

```text
run_fixtures:  446 PASS / 0 FAIL over 446 dirs
run_crosscheck: 10 PASS / 0 FAIL over 10 modules
BINDING GATE OK (112 std files; 94 by-path = 82 public/core + 11 PAL + 1 data)
STDLIB GATE OK
```

Safe gates: `run_crypto_safe` 1/1, `run_ecc_safe` 2/2, `run_gpa_safe` 9/9,
`run_phase33_safe` 1/1.

## Credential hygiene

`scripts/check_credential_hygiene.sh`: **CREDENTIAL HYGIENE OK** — committed
secret patterns, Bilibili/upos/cookie/WBI/`bili_jct`/`SESSDATA`/`qrcode_key`/
`X-Upos-Auth`, IRC crash redaction, and credential-to-log calls are all clean.

## Kit docs

`scripts/win32_cross/prepare_p5_all_kit.sh` now labels the kit v177 and defaults
to the work compiler. `lin_bin/README.md` and `lin_bin/cookbook.md` describe the
all-milestones kit: 17 apps, 17 prebuilt EXEs, 102 wrappers, source-only
`src/`, prebuilt smoke steps, exact OWC commands, and the OWC/Win98/MSVC
limitations. Current seed docs already carry v177/446 from Task 10; historical
v176/M4D sections remain historical.

## Deferred minors

Carried from the task ledger; none is a Task 16 blocker.

- Universal literal gate counts decoded bytes, not escaped emitted token bytes;
  the shared writer still enforces the emitted-byte cap.
- Aggregate generated-C gate defaults to the 65535 OWC boundary; the stricter
  4096 emitter gate is run separately (both pass here).
- Some UI matrix greps are broad; the clipboard assertion lives in the ui_gfx
  tier; several event tests inject raw messages or synthetic `UiEvent`s rather
  than driving every path through a real user device.
- Undersanded live resize still does not repaint; Task 14/15 cover geometry and
  window evidence, not a source-level resize-repaint fix.
- UI settings apply ignores a `gfxSetTheme` failure on load; theme/grid
  persistence toggle coverage waits for app tasks.
- TOFU pin stores and modal host buffers are fixed-size and can truncate very
  long hosts; mismatch paths are hard-blocked.
- z9edit `--ctrl-test` synthesizes `ch`/VK input rather than using a physical
  keyboard; `gfx.md` modifier wording was historically stale.
- Several tier `ZIG` header comments still name v176; the executed compiler is
  v177.
- The credential-hygiene parenthesis heuristic can miss an unbalanced literal.
- Pre-existing lower-depth 8-pin records are stale at both v176 and v177; not
  part of this task's gate set.

## Operator gate

All of the following remain operator-only **PENDING**:

- OpenWatcom `wcc386`/`wlink` compile and Win98/WinXP run of all 17 source apps;
- MSVC 6 compile;
- real Win98 hardware, tray/menu/QR/clipboard/printer behavior;
- live archive.org/bsky.social/YouTube, Gemini capsules, IRC servers, CUPS
  devices, OAuth consent, PQ TLS endpoints, and live network behavior.

Minimum local kit handoff:

1. Run a prebuilt smoke from `C:\P5KIT\prebuilt\<app>`.
2. OWC literal-sensitive proof: `cd C:\P5KIT\src\z98sky`, run
   `z98sky_owc_nocrt.bat`, then `z98sky.exe gemini://geminiprotocol.net/`.
3. OWC shell-header proof: `cd C:\P5KIT\src\z98drop`, run
   `z98drop_owc_nocrt.bat`, then `z98drop.exe --qr`.
4. Build the remaining 15 apps with their `_owc_nocrt.bat` wrappers.

A clean OWC compile and a run with no startup `int3`/`03H` trap and no
`shellapi.h ... E1057` is the minimum OWC pass. It is not a Win98 hardware
claim.

No push, no remote merge, no final-review verdict in this document.
