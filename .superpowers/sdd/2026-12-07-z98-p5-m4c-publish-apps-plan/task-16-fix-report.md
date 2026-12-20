# Task 16 fix report — P5-M4C whole-branch final review

Base: `b21cfdbd` on `p5/m4c-publish-apps`
Scope: operator-ruled credential core-dump suppression plus three minor docs/kit fixes.
No plan amendment, stdlib, seed, merge, or push.

## Changed files

- `examples/z98/common/cred.zig`
  - Added read-only `pub fn hasSecrets() bool` returning `g_reg_count != 0`.
    Exposes no secret bytes.
- `examples/z98/z98arch/main.zig`
- `examples/z98/z98sky/main.zig`
- `examples/z98/z98up/main.zig`
- `examples/z98/z98res/main.zig`
  - Crash handlers now call `std.debug.writeCoreDump` only when
    `!cred.hasSecrets()`. The redacted `crash.log` backtrace path is unchanged.
- `examples/z98/common/tests/cred_test.zig`
  - Added lifecycle checks: no secret registered -> false; after save -> true;
    after load -> true; after forget -> false. Existing redaction tests kept.
- `lin_bin/cookbook.md`
  - `z98up — YouTube upload (P12)` -> `(P8)`.
- `examples/z98/z98res/resident.ini.sample`
  - Added disabled ASCII `[clip]` block (`clip_enabled=0`, `clip_ttl=300`,
    `host=`, `port=8081`) matching docs.
- `scripts/win32_cross/prepare_p5_m4_kit.sh`
  - Generated kit cookbook: z98drop QR URL limit `53` -> `134` bytes.
  - Embedded kit `resident.ini.sample` gained the same disabled `[clip]` block.

## Commands and results

Compiler: `/tmp/p5m4c_work/zig1_5_clean` (v174 work compiler).

1. Focused shared credential/common gate:
   `ZIG=/tmp/p5m4c_work/zig1_5_clean sh examples/z98/common/tests/tier_common.sh`
   - `TIER_COMMON PASS` — 2 passed, 0 failed.
   - `cred_test` output confirmed:
     - `hasSecrets_none 1`
     - `hasSecrets_lifecycle_save 1`
     - `hasSecrets_lifecycle_load 1`
     - `hasSecrets_after_forget 1`
     - `cred_test ok`

2. Crash-handler app tiers (all PASS):
   - `ZIG=/tmp/p5m4c_work/zig1_5_clean OUT=/tmp/p5m4c_fix_arch sh examples/z98/z98arch/tests/tier_arch.sh`
     - `TIER_ARCH PASS` — 9 passed, 0 failed; no-CRT Win9x build + import gate PASS.
   - `ZIG=/tmp/p5m4c_work/zig1_5_clean OUT=/tmp/p5m4c_fix_sky sh examples/z98/z98sky/tests/tier_sky.sh`
     - `TIER_SKY PASS` — 8 passed, 0 failed; no-CRT Win9x build + import gate PASS.
   - `ZIG=/tmp/p5m4c_work/zig1_5_clean OUT=/tmp/p5m4c_fix_up sh examples/z98/z98up/tests/tier_up.sh`
     - `TIER_UP PASS` — 11 passed, 0 failed; no-CRT Win9x build + import gate PASS.
   - `ZIG=/tmp/p5m4c_work/zig1_5_clean OUT=/tmp/p5m4c_fix_res sh examples/z98/z98res/tests/tier_res.sh`
     - `TIER_RES PASS` — 12 passed, 0 failed, 6 pending (Win98-only items);
       no-CRT build, import gate, Wine `--self-test`, and Run-key checks PASS.

3. Credential hygiene:
   `sh scripts/check_credential_hygiene.sh`
   - `CREDENTIAL HYGIENE OK`, exit 0.

4. Script syntax:
   `sh -n scripts/win32_cross/prepare_p5_m4_kit.sh`
   - OK.

5. Stale-text sweep:
   - No remaining `53 bytes` in `scripts/win32_cross/prepare_p5_m4_kit.sh`
     or `lin_bin/cookbook.md`.
   - `git diff --check` clean.

The full 434-dir stdlib gate was not rerun; no stdlib changed.

## Concerns

- `examples/z98/z98shot/main.zig`, `z98time/main.zig`, and
  `undersanded/app.zig` also write core dumps, but they do not use the
  credential helper/store and were outside the explicit four-handler finding.
- `lin_bin/p5m4_kit/` is an ignored generated tree, not tracked; only the
  generator text was updated. Regenerating the kit will produce the 134-byte
  text and the disabled `[clip]` sample.
- As ruled, credential-bearing apps intentionally produce no `crash.dmp`;
  only the redacted `crash.log` is written.
