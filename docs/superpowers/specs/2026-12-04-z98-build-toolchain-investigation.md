# Z98 P5-M2 — Build and Runtime Toolchain Conformance (Investigation I2)

Status: investigation complete. This document is the main I2 analysis output;
the focused `repro/mi_matrix/mingw_*` NOTES files are companion evidence. It
does not change product, stdlib, compiler, kit-generator, app, script, test, or
seed code.


Authority: `docs/superpowers/plans/2026-12-04-z98-p5-m2-bytes-in-out-plan.md`
§"After operator tried M1/M2 apps" and §"Investigation Task I2".
Worktree `/workspace/znineeight`, branch `zig1_start`, base HEAD `988f6fc6`.
Kit v1 `lin_bin/p5_m2_kit/` was generated at `bc870b0f` (git-ignored).

## 1. Verdict summary

- **GO for F2**, under the frozen contract in §11. **Not BLOCKED.**
- The toolchain failures split into four independent classes:
  1. **App-library ownership.** Compiler-generated build scripts carry only a
     generic base library set. The kit's OWC wrappers add per-app libraries by
     hand; the MinGW path has no equivalent. The visible `z98res` MinGW link
     failure (and fresh reproductions for `z98shot`/`qrtool`/`z98drop`) are
     under-link, not bad C. F2 must make the app/kit manifest authoritative.
  2. **Log integrity.** OWC and MinGW share `00.txt`, OWC leaves per-TU
     `.err` files, and MinGW stderr is never recorded. The kit-v1 MinGW
     directory contains OWC diagnostics
     (`z98drop/mingw_out/main_E62FAFF1.err`), and the real MinGW linker errors
     were lost to the console. F2 must separate and capture both streams.
  3. **`z98drop` MinGW runtime crash.** The reported `exception 05H` /
     `EAX=0` / `0xAAAAAAAA` capture is a **stale/mismatched generated-C/stdlib
     artifact set**, not a live app or current generated-C defect. It reproduces
     under Wine from the stored `prog.exe` and is an `int $0x5` trap in
     `fillRandom`; the stale objects contain no CryptoAPI imports. Re-emitting
     the current `z98drop` with v160 reproduces the kit C byte-for-byte;
     compiling that C with the current MinGW emits the real
     `CryptAcquireContextA`/`CryptGenRandom` imports; the fresh CRT and no-CRT
     builds run under Wine into the resident loop. No product fix is indicated;
     F2's regenerated kit and provenance rules make the stale capture
     impossible to misread.

  4. **C89 warnings.** `long long` is a required, deliberate 64-bit extension
     under the frozen 32-bit layout; it is the sanctioned extension. The other
     warning classes are pre-existing generated-C type/dialect findings and are
     not hidden by F2. §9 freezes the policy.
- `qrtool` needs a **DirectX7 header preflight**, not a headless app split. The
  `-osw` dump includes `std_gfx_pal` for every qrtool build because
  `@isWindows()` is compile-target folded, so even the BMP/console build
  compiles `<ddraw.h>`. A split would be an app change outside F2. The
  compiler must not learn DirectX policy; the app manifest plus a kit preflight
  probe own it.

## 2. Baseline artifacts

| Artifact | Value |
|---|---|
| Compiler (v160 gate) | `/tmp/p5m2_binding_std/zig1_5_clean` |
| Compiler md5 | `9b0f17fb245692bd4a93bc8008d4ef7c` |
| Seed archive | `release/seed/zig1-seed.tgz` md5 `c2be9bde4163a00de7ab53d561fa7fe3` |
| Kit generator | `scripts/win32_cross/prepare_p5_m2_kit.sh` |
| Kit v1 | `lin_bin/p5_m2_kit/` (git-ignored) |
| MinGW used for I2 re-runs | `i686-w64-mingw32-gcc` (GCC 12-win32) |
| Wine used for I2 re-runs | `/usr/bin/wine` (32-bit PE) |

The current kit C is exactly the v160 emission: re-emitting `z98drop` gives
`drop_679B6EA1.c` md5 `1f74fc0866ffea870a92dd6131898853`,
`main_E62FAFF1.c` md5 `f7607d4f91d3115efed7d338beb6ba48`, and
`zig_special_types.h` md5 `78b9f9af120a69ca77d58834532b7257`, matching the kit.

## 3. Per-app build inventory

Shipping wrappers are in `scripts/win32_cross/prepare_p5_m2_kit.sh:187-195`.
The generated scripts are emitted by `sf/src/c89_emit.zig` (OWC CRT
`:10902-10934`, OWC no-CRT `:10866-10900`, MinGW CRT `:10940-10958`, MinGW
no-CRT `:10960-10978`, POSIX/MinGW `:10495-10550`).

| App | Subsystem | App link libraries (authoritative) | DirectX7 header | Output names | Variants |
|---|---|---|---|---|---|
| `z98time` | console | kernel32, wsock32 (winmm in generated base) | no | `z98time.exe` | OWC CRT wrapper; generated CRT/no-CRT |
| `qrtool` | console + GUI | kernel32, user32, gdi32 | **yes** | `qrtool.exe`, `qrtool_gui.exe` | OWC CRT console; OWC GUI `nt_win`; generated MinGW CRT/no-CRT |
| `z98shot` | console | kernel32, user32, gdi32, shell32, advapi32 | no | `z98shot.exe` | OWC CRT wrapper; generated CRT/no-CRT |
| `z98drop` | console | kernel32, wsock32, user32, shell32, advapi32 (winmm in generated base) | no | `z98drop.exe` | OWC CRT wrapper; generated MinGW CRT/no-CRT |
| `z98res` | GUI/tray (`nt_win`) | kernel32, user32, shell32, wsock32, advapi32, gdi32 | no | `z98res.exe` | OWC GUI `nt_win`; generated MinGW CRT/no-CRT |

Facts verified from the emitted C, not app names:

- `z98time`: net/wsock32 only; no user32/shell32/advapi32.
- `qrtool`: reaches `std_gfx_pal` and `<ddraw.h>`; uses user32 window/clipboard
  and gdi32 DIB/BitBlt.
- `z98shot`: GDI capture + clipboard/user32 + registry/ShellExecute
  (advapi32/shell32).
- `z98drop`: resident window/user32 + shell32 tray + advapi32 registry/CryptoAPI
  + wsock32.
- `z98res`: resident tray/menu/user32 + shell32 + advapi32 CryptoAPI/registry +
  wsock32 + gdi32 capture.

CRT/no-CRT split: every generated family emits both (`*_crt`, `*_nocrt`); the
Win9x-default alias is no-CRT (`build_target.bat` → `build_target_nocrt.bat`).
The kit's OWC wrappers call the **CRT** generated script (`build_owc_crt.bat`)
and then relink. The operator's MinGW runs mixed variants (`z98drop` CRT,
`qrtool`/`z98res` no-CRT). This mixed variant choice must become explicit in the
manifest; it is not currently documented in the kit.

## 4. What the compiler-generated scripts know and omit

- POSIX/MinGW `build_target.sh` link: `-lgcc -lkernel32 -lwinmm`, plus
  `-lwsock32` when the net prelude is emitted (`sf/src/c89_emit.zig:10513-10529`).
  It does not add gfx/user32/gdi32/shell32/advapi32.
- MinGW CRT/no-CRT `.bat` link: `-lkernel32 -lwinmm`, plus `-lwsock32` for net
  and `-luser32 -lgdi32` when the ddraw include is present
  (`:10713-10741`). It does not add shell32/advapi32.
- OWC CRT/no-CRT `.bat` link: `kernel32,winmm` plus `wsock32` for net
  (`:10926-10929`, `:10892-10895`). It does **not** add gfx user32/gdi32, still
  less shell32/advapi32.
- MSVC CRT/no-CRT `.bat` (`:10811-10818`) adds gfx user32/gdi32. Only the
  MinGW `.bat` and MSVC `.bat` have the ddraw-based gfx hint; OWC `.bat` and
  `build_target.sh` do not. This inconsistency proves the in-script lib list is
  not a complete app dependency model.

Observed consequences from fresh v160 emissions using the generated MinGW
**no-CRT** `build_target.sh` (its link line is the POSIX/MinGW row above, not
the `.bat` row):

| App | `build_target.sh mingw` rc | undefined-reference lines | unique symbols |
|---|---:|---:|---:|
| `z98time` | 0 | 0 | 0 |
| `qrtool` | 1 | 104 | 51 |
| `z98shot` | 1 | 26 | 21 |
| `z98drop` | 1 | 45 | 33 |
| `z98res` | 1 | 58 | 45 |

- `z98drop` CRT `.bat` links only because the CRT specs implicitly add
  user32/advapi32/shell32; its no-CRT path fails as above.
- OWC `qrtool`/`z98shot`/`z98drop`/`z98res` generated links also omit
  user32/gdi32/shell32/advapi32; kit v1 only works because the wrappers relink
  with the app libs.

Repro: `repro/mi_matrix/mingw_app_libs_missing_xmod/` (dump + `build_target.sh`
failure + successful relink with the app libs). The C itself is valid; the
missing policy is the defect. The fixture is host-corpus neutral via folded
`@isWindows()`: the host dump emits no `<shellapi.h>` and host gcc compiles it,
while the `-osw` dump still reaches the Windows modules.

## 5. Build-ownership decision (frozen)


**Rule: compiler scripts stay generic; the app/kit manifest is the sole
authority for app-specific link libraries, subsystem, DirectX7 header
requirement, and output names.**

- "Generic" means: reachable-module list, runtime support files, toolchain
  flags, and a base runtime library set. No app names, no per-app conditionals,
  no subsystem/output policy, no DirectX policy.
- The compiler already emits feature-based base libs. F2 does **not** need to
  remove them, but they are a lower bound, never the final app link. No
  compiler/stdlib/app source change is required for F2.
- The kit generator owns a manifest entry per app. Minimum fields:
  `entry`, `variants[]`, `needs_dx7`, `config_samples`. Each `variants[]` item
  carries `{ toolchain (`owc`|`mingw`), crt (`crt`|`nocrt`), output,
  subsystem (`nt`|`nt_win` for OWC; `console`|`windows` for MinGW),
  libs }`. There is no singular app-level subsystem.
- The verified default map is per variant:
  - `z98time`/`z98shot`/`z98drop`: OWC console (`nt`) and MinGW console
    (`-mconsole`).
  - `qrtool`: OWC console `qrtool.exe` plus OWC GUI `qrtool_gui.exe`
    (`nt_win`); MinGW console only (no `-mwindows` variant is generated).
  - `z98res`: OWC GUI `z98res.exe` (`nt_win`); **MinGW console is
    intentional** because the generated MinGW path has no windowed subsystem
    variant and MinGW is a cross-check, not the Win98 tray gate.

- Both toolchains final-link from the manifest. The existing OWC wrapper
  pattern (compile with the generated script, then relink from `*.obj`) is
  correct and extends to MinGW: call the generated MinGW script for compile,
  require a compile sentinel (`c_exit.o`), then relink all `*.o` with the
  manifest libs/subsystem/output. The generated link result is not trusted.
- Generated scripts remain usable directly for compile diagnosis, but the kit
  README must state that wrappers/manifest are the supported app build path.

## 6. `z98drop` MinGW runtime crash diagnosis

**Classification: stale/mismatched generated-C/stdlib artifact set. Not app
logic, not current generated C, not startup/no-CRT, not the resident loop, not
missing config, not a current MinGW ABI defect. It is not a warning and not an
OWC failure.**

Evidence:

- The reported capture is `z98drop/mingw_out/Mingw_error.txt`: `exception 05H`,
  `EAX=00000000`, `EIP=00406857`, stack with `0xAAAAAAAA` poison.
- Under Wine the stored `mingw_out/prog.exe` reproduces the same signature at
  `EIP=00406855` with `EAX=0` and the same poison pattern. Disassembly shows
  `0x00406855` is `int $0x5`, immediately after the two `nullCstr()` calls in
  `_zF_A919DEDF_fillRandom` and where the CryptoAPI call belongs.
- The stale object `drop_679B6EA1.o` has **no** undefined
  `CryptAcquireContextA`/`CryptGenRandom`/`CryptReleaseContext`,
  `GetCurrentProcessId`, or `GlobalMemoryStatus`; it contains `int $0x5` traps
  in several modules. The stale binary imports USER32 + msvcrt but not
  ADVAPI32/SHELL32 and carries an older MinGW libgcc SJLJ/EH marker. It is a
  different/inconsistent generated-C/stdlib artifact set than the current
  v160 kit C, not evidence about that C.
- Re-emitting current `z98drop` with v160 reproduces the kit C byte-for-byte
  (§2). Compiling that C with current MinGW produces a normal `fillRandom` with

  indirect calls through `__imp__CryptAcquireContextA@20`,
  `__imp__CryptGenRandom@12`, and `__imp__CryptReleaseContext@8`; no `int $0x5`.
- Fresh builds (CRT and no-CRT with the missing app libs supplied) start under
  Wine, create `drop.state`/`drop.log`, log `listen`, and stay resident until
  the harness timeout. No crash.

`0xAAAAAAAA` is the Z98 `-fsafe` undefined-local poison; it is not the cause.
The trigger is the stale object's `int $0x5` trap. F2 needs no product fix; it
must regenerate the kit and capture evidence from one consistent toolchain run.
The repro notes are in
`repro/mi_matrix/mingw_z98drop_crash_provenance_xmod/`.

## 7. Log-integrity defect and frozen F2 log requirements

Observed defect:

- `z98drop/mingw_out/main_E62FAFF1.err` is byte-for-byte an OWC diagnostic file
  (`E1026`, `E1009`, `E1010`), also present in `z98drop/owc_out/`. OWC `.err`
  files are per-TU; they survive and are read as MinGW output.
- Both generated families truncate the same `00.txt`; each run overwrites the
  other. MinGW gcc diagnostics go to stderr; the `.bat` sends stdout to
  `00.txt` and leaves stderr on the console. Win9x `command.com` has no
  `2>`/`2>&1` (`sf/src/c89_emit.zig:10551-10553`; prior plan
  `2026-11-03-z98-0.21.1-hotfix-plan.md:17`), so the `.bat` cannot record
  MinGW stderr.
- Consequently `qrtool/mingw_out/00.txt` and `z98res/mingw_out/00.txt` end in
  `BUILD FAILED` with no linker diagnostics; the real errors were console-only.
- Repro/evidence notes: `repro/mi_matrix/mingw_log_separation_origin_xmod/`.

Frozen F2 requirements (exact):

1. **Distinct log names and roles.** OWC evidence uses `owc_00.txt` plus
   per-TU `owc_<tu>.err`. MinGW evidence uses a single `mingw_build.log`
   containing every command and both stdout and stderr. No toolchain writes or
   reads the other's names.
2. **Both streams captured.** OWC already emits per-TU diagnostics; the wrapper
   must preserve them under the `owc_` names. MinGW must be run in a
   stderr-capable harness (POSIX `sh`/Wine/MSYS, `> log 2>&1`) so compile and
   link stderr is recorded. The Win9x `command.com` `.bat` is not accepted as
   MinGW evidence; it may remain convenience-only and must say so.
3. **Clean start per toolchain.** Each run clears only its own log names; it
   never deletes or reinterprets the other toolchain's files.
4. **Cross-signature validation.** Kit validation fails if an OWC log contains
   gcc diagnostics (`undefined reference`, `gcc:`, `error:`) or if a MinGW log
   contains OWC diagnostics (`Error! E####`, `Warning! W####`, `Note! I####`).
   A failed build must leave a non-empty stderr log.
5. **No stale evidence.** Kit regeneration removes old per-toolchain logs before
   building; the evidence directory is not copied between toolchains.

## 8. `qrtool` DirectX7 decision

**Decision: DirectX7 header preflight, no headless app split.**

- `qrtool` imports `std_gfx` under `if (@isWindows())`; for the `-osw` target
  that folds true, so `std_gfx_pal` and its `@cInclude("<ddraw.h>")` are in the
  dump for the BMP/console path too. The kit compiles every emitted `.c`, so
  `ddraw.h` is a build requirement for all qrtool variants, not only
  `--show`.
- A headless split would require an app/compiler change (a build-time feature
  switch or separate entry). That is outside F2 and unnecessary: the runtime
  already only opens a window on `--show`, and DirectDraw is loaded
  dynamically, so no ddraw import library is linked.
- F2 manifest marks `qrtool.needs_dx7 = true` and the kit generates a preflight
  probe for that app: a one-line `#include <ddraw.h>` compile with the same
  toolchain/include path, run before the app build, with a clear failure
  message and log. OWC uses the operator's OWC include path; MinGW uses the
  cross include path. The compiler does not learn DirectX policy; the existing
  feature-based ddraw lib hint stays a lower bound and the manifest supplies
  `user32`/`gdi32`.

## 9. MinGW C89 warning classification and `long long` policy

Warning counts from compiling the kit sources with the MinGW CRT flags
(`-std=c89 -O2 -pedantic -Wall`, `-I<app>`), per app:

| Class | z98time | qrtool | z98shot | z98drop | z98res |
|---|---:|---:|---:|---:|---:|
| `-Wlong-long` | 377 | 158 | 172 | 388 | 423 |
| `-Wpointer-sign` | 24 | 29 | 14 | 23 | 27 |
| `-Wpedantic` (array qualifiers) | 20 | 2 | 1 | 20 | 21 |
| `-Wdiscarded-array-qualifiers` | 20 | 0 | 0 | 20 | 20 |
| `-Wmaybe-uninitialized` | 10 | 0 | 0 | 10 | 10 |
| `-Wincompatible-pointer-types` | 9 | 8 | 8 | 9 | 9 |
| `-Wattributes` (dllimport redecl) | 4 | 2 | 3 | 9 | 12 |
| `-Wunknown-pragmas` (`#pragma comment`) | 4 | 0 | 0 | 8 | 10 |
| `-Wint-conversion` | 3 | 1 | 2 | 4 | 4 |
| `-Warray-bounds` | 3 | 4 | 0 | 3 | 7 |
| `-Wtautological-compare` | 0 | 0 | 1 | 1 | 1 |
| `function called through a non-compatible type` | 2 | 1 | 11 | 32 | 34 |

Classifications:

- **`-Wlong-long`: sanctioned 64-bit extension.** The frozen layout needs
  i64/u64/f64 = 8 bytes, align 8; C89 has no 64-bit type. The emitter uses
  `long long`/`unsigned long long` and `ULL` constants deliberately
  (`zig_compat.h:29-32`). The POSIX/MinGW `build_target.sh` already adds
  `-Wno-long-long`, but it also adds `-Wno-pointer-sign
  -Wno-implicit-function-declaration` (`sf/src/c89_emit.zig:10511`,
  `:10515`); the Windows MinGW `.bat` adds neither. `build_target.sh` is not
  the F2 app wrapper because its extra suppressions would hide classes this
  investigation requires visible.

- **`-Wunknown-pragmas`:** the MSVC `#pragma comment(lib,"wsock32.lib")` in the
  net prelude. Harmless on MinGW; the link manifest owns libs.
- **`-Wattributes`:** the injected `Shell_NotifyIconA`/`gethostname`
  prototypes redeclare system functions without `dllimport`. MinGW still
  resolves the import (fresh `z98drop` imports `_imp__Shell_NotifyIconA@8`);
  this is a stdlib-injection spelling/policy item, not a build failure. F1 may
  change the injection spelling, but this warning is independent.
- **`-Wpointer-sign`, `-Wincompatible-pointer-types`,
  `function called through a non-compatible type`, `-Wint-conversion`:** the
  generated C casts/passes i32/u32-shaped values to Win32 types such as
  `LPCSTR`, `DWORD*`, `LARGE_INTEGER*`, `struct hostent*`, or `HMODULE 0`.
  These are pre-existing generated-C type-model findings. They are benign on
  i386 for the observed call shapes, but they are not hidden by F2.
- **`-Warray-bounds`, `-Wmaybe-uninitialized`, `-Wpedantic` array qualifiers,
  `-Wdiscarded-array-qualifiers`, `-Wtautological-compare`:** pre-existing
  generated-C quality signals. Several (bounds/uninitialized) follow from
  `pal_trap()` not being declared `noreturn`, so GCC cannot prune the trap
  path; they are not current runtime failures because `pal_trap()` traps. They
  are outside F2 scope and must stay visible for a separate compiler-quality
  task.

**Frozen warning policy:** the F2 MinGW wrapper compile line is exactly

```text
gcc -m32 -mconsole -static-libgcc -std=c89 -O2 -pedantic -Wall -Wno-long-long \
  -c -D_WIN32 -DZIG_WIN32 [-DZIG_NO_CRT] -DWINVER=0x0410 \
  -D_WIN32_WINNT=0x0410 -D_CRT_SECURE_NO_WARNINGS \
  -D_CRT_NONSTDC_NO_DEPRECATE -I. <file.c>
```

for CRT, with `-DZIG_NO_CRT` added for no-CRT. `-Wno-long-long` is the single
sanctioned-extension allowance. The wrapper must **not** inherit
`-Wno-pointer-sign` or `-Wno-implicit-function-declaration` from
`build_target.sh`; it may call the generated `build_mingw_crt.bat`/
`build_mingw_nocrt.bat` compile prefix (which lacks them) and then relink, or
replicate the exact flag set above. No `-w`, no `-Wno-everything`, and no
blanket suppression of the other classes. A warning gate (if added) compares
the classified classes and fails on new classes; it must not turn the remaining
classes into hidden output. F2 does not claim a warning-free build.


## 10. Other findings

- The kit README says DirectX7 headers are needed only for `qrtool --show`
  (`prepare_p5_m2_kit.sh:263-265`, `:369-380`). That is incomplete: the console
  build also compiles `std_gfx_pal`. F2 corrects the wording and adds the
  preflight.
- The kit does not document MinGW build commands or wrappers; the operator
  improvised and mixed CRT/no-CRT. F2 adds manifest-driven MinGW wrappers and
  documents the variant per app.
- The generated OWC script and the kit OWC wrapper both link; the wrapper
  discards `prog.exe` and relinks. This is safe but must remain wrapper-owned;
  F2 keeps the compile-then-relink pattern for both toolchains.
- The generated script family names (`build_target_*` MSVC, `build_owc_*`,
  `build_mingw_*`) are toolchain variants, not app variants. They must stay
  generic; app variants belong in the manifest/wrappers.

## 11. Frozen F2 contract

### 11.1 Product scope

- **Kit generator only:** `scripts/win32_cross/prepare_p5_m2_kit.sh` (and any
  small helper it sources), plus generated README/preflight/wrapper content.
- **No compiler, stdlib, runtime, app, seed-source, or ABI changes** are needed
  or authorized by I2. The stale crash has no product fix; the under-link is
  fixed by manifest wrappers; the warning policy is a documented flag.
- Do not modify `scripts/stdlib/check_win32_bindings.sh`, F1 emitters, app
  `.zig` sources, or the generated C emission logic for F2.

### 11.2 Manifest authority

- Add one app manifest entry per app with: entry, a `variants[]` list, and
  `needs_dx7`/config samples. Each variant carries toolchain (`owc`/`mingw`),
  CRT/no-CRT, output name, subsystem for that toolchain/variant, and the
  complete library set. There is no singular app-level `subsystem` field.
- The manifest library lists are complete and authoritative, at least the
  values in §3. Generated script libs are a lower bound and are never trusted
  as the final link.
- Both OWC and MinGW wrappers compile with the generated script (or the exact
  generated compile flags) and then relink from all objects with the manifest
  variant libs/subsystem/output name. A compile sentinel
  (`c_exit.o`/`c_exit.obj`) distinguishes compile failure from link failure.
- The verified defaults are the per-variant map in §5. In particular,
  `z98res`'s OWC variant is `nt_win` GUI; its MinGW variant is intentionally
  `-mconsole` because no MinGW GUI variant is generated and MinGW is the
  cross-check path, not the Win98 tray gate.

### 11.3 Logs

Implement §7 exactly: distinct OWC/MinGW names, both streams captured in the
supported MinGW harness, clean per-toolchain start, and cross-signature
validation. The Win9x `command.com` `.bat` is not accepted as MinGW evidence.

### 11.4 DirectX7

Implement §8: manifest `needs_dx7`, a kit-generated preflight probe per
required toolchain, clear failure text/logs, no headless split, no new compiler
DirectX knowledge. No DDRAW import library (runtime loads `ddraw.dll`
dynamically).

### 11.5 Runtime disposition

- Regenerate the kit from v160 (or the F1 build if F1 lands first) and record
  the compiler/seed identity.
- Build `z98drop` fresh in the regenerated kit and record that it starts, logs
  `listen`, creates `drop.state`, and enters the resident loop under Wine
  (CRT and the manifest-selected variant). Do not reuse the stale
  `mingw_out/prog.exe` as evidence.
- The stale `int $0x5` capture is documented as stale
  generated-C/stdlib-artifact provenance, not a product defect. Do not chase
  old-toolchain artifacts.

### 11.6 Warning policy

Implement §9 exactly: the frozen MinGW wrapper compile line with
`-Wno-long-long` as the single sanctioned extension. Do not inherit
`-Wno-pointer-sign`/`-Wno-implicit-function-declaration` from
`build_target.sh`; keep the other classes visible. Do not add blanket
suppression. Do not claim warning-free.

### 11.7 Done criteria

1. Regenerated kit has a manifest-driven wrapper for every app and both
   toolchains, with complete per-variant libs/subsystem/output.
2. Fresh no-CRT MinGW links succeed for `z98time`, `qrtool`, `z98shot`,
   `z98drop`, `z98res` (with their app libs), and OWC wrappers carry the same
   complete libs.
3. OWC and MinGW logs are separate, non-empty on failure, and free of the other
   toolchain's signatures.
4. `qrtool` preflight fails clearly when `<ddraw.h>` is unavailable and passes
   when it is; console and GUI wrappers both build.
5. Fresh `z98drop` runs to the resident loop under Wine in the selected
   variant; the stale crash is not reproduced from the regenerated kit.
6. MinGW compile logs use the frozen wrapper line: only `-Wno-long-long`;
   `-Wno-pointer-sign` and `-Wno-implicit-function-declaration` are absent, so
   all other warning classes remain visible and recorded.
7. Operator OWC/Win98 hardware re-test remains the authority for OWC compile,
   link, and runtime behavior; F2 makes no hardware success claim.


## 12. Residual risks / concerns

- **MinGW stderr on Win98.** `command.com` cannot merge streams. F2's answer is
  to make the POSIX/Wine/MSYS harness the supported MinGW evidence path. If the
  operator insists on `.bat`-only MinGW runs, stderr capture remains impossible
  without an external helper; that is a documented limitation, not a hidden
  workaround.
- **Manifest drift.** Two lib lists (OWC names vs MinGW `-l` names) can drift.
  F2 should keep one canonical list per toolchain in the manifest and validate
  that every app links; do not infer libs from headers in the wrapper.
- **Remaining warning classes.** Pointer-sign, non-compatible-type,
  int-conversion, array-bounds, maybe-uninitialized, and array-qualifier
  warnings are pre-existing. They are not F2 blockers but should be scheduled
  as a separate compiler-C-quality task; suppressing them would violate the
  "do not hide unrelated errors" rule.
- **OWC hardware.** OWC 1.9 acceptance/link/run on Win98 remains hardware-only;
  local MinGW/Wine cannot authorize OWC policy or ABI.
- **qrtool preflight path.** The kit can only probe the toolchain it is given;
  the operator must put the DirectX7 SDK headers on the OWC include path. The
  manifest/preflight makes the failure explicit instead of a late compile error.

## 13. Final GO / NO-GO

**GO for F2** under the frozen contract in §11. **Not BLOCKED.**

Confidence: per-app library needs are verified from the emitted C and the
generated script lines; the under-link reproduces for MinGW no-CRT; the
`z98drop` crash is reproduced under Wine and traced to a stale artifact, while
the current v160 C re-emits byte-for-byte and builds/runs fresh; the log defect
is visible in the kit captures and has a concrete separation requirement; and
the `long long` policy follows directly from the frozen 32-bit layout. The only
unresolved items are hardware-only OWC/Win98 behavior, documented MinGW
stderr-capture limits, and pre-existing warning triage outside F2 scope.
