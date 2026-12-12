# Z98 P5 Post-M4D OWC and UI/X Repair Design

**Date:** 2026-12-11
**Status:** Approved design; implementation plan follows
**Milestone:** Post-M4D repair, before operator functional testing

## 1. Intent

M4D delivered the native-client apps and the all-milestones kit, but the operator found two release blockers while inspecting the generated OWC outputs and the live UI:

1. Several OWC builds do not compile, and several that compile crash at startup before any app logic runs.
2. The Gemini, IRC, and print UIs are only skeletons. Live input, colour, geometry, scrolling, and several core workflows are broken or missing.

The operator will not test app functionality until both blockers are repaired. This design defines the repair, its evidence rules, and the mandatory investigation/fix gate.

## 2. Goals

- Fix OWC compile failures in the shared Windows binding source, not in generated kit files.
- Reproduce and investigate the OWC startup crashes with the existing handled `.exe` files under Wine before changing any fix.
- Determine whether the crash requires a compiler fix. If a workaround is possible without a compiler change, document a new compiler defect and repro in the compiler-defect ledger for a separate compiler-only fix.
- If the investigation confirms a compiler defect that must be fixed now, add a compiler fix, mi_matrix corpus repro, and compiler gates.
- Repair the shared UI substrate: geometry, palette/theme, raw input, focus, resize, scroll, frames, modal and list behaviour.
- Bring every affected app to usable full-screen UX. Known affected: `z98gem`, `z98irc`, `z98print`, `Undersanded`, and `z9edit`; inventory all kit apps and stop for an amendment if another affected app is found.
- Default theme: **solarized**. White remains available.
- Freeze one seed, **v177**, only after all compiler/stdlib changes are complete.
- Regenerate the all-milestones kit and stop for operator OWC/hardware/functional testing.

## 3. Non-goals

- No real Win98 hardware signoff in this change.
- No OWC compiler installation or OWC execution acceptance if the environment cannot provide OWC.
- No new protocol features beyond the UI/X repair.
- No unrelated refactoring of M4D protocol codecs or publish apps.
- No second seed rotation. The plan uses v177 only.
- No relitigating M4D scope or app inclusion.

## 4. Anti-goals

- Patching generated kit headers or binaries instead of shared source.
- Declaring the OWC crash fixed from static inspection alone after the investigation identified a reproducible Wine crash.
- Hiding the compiler defect behind an app-only workaround without documenting it.
- Shipping a UI that is still a teletype grid: unreadable text, dead wheel, no scrollback, no focus indication, or dead picker.
- Treating synthetic `UiEvent` fixture passes as proof that live PAL input works.
- Starting app functional testing before OWC and UI/X gates pass.

## 5. Constraints

- Operator is sole authority. Plan text is the only authorization.
- Ambiguity or contradiction is a HARD STOP.
- Use `edit`/`fastedit` for source edits; no Python/sed/awk source rewrites.
- No destructive git operations; no push.
- Hardware, Win98, OWC, MSVC, and live services remain operator-only gates.
- Existing dirty files (`STD_README.MD`, `examples/Refactor std-examples.md`, `scripts/win32_cross/prepare_p5_all_kit.sh`) are not to be mixed into investigation commits unless a task explicitly names them.
- Z98 restrictions remain binding: no generics/traits/methods, fixed buffers, no hidden heap, no `defer` RAII rewrite, no untested compiler abstractions.

## 6. Approved task ordering

The operator requires:

1. **Task 1I** OWC compile-failure investigation.
2. **Task 2I** OWC runtime-crash investigation, using the existing handled `.exe` files under Wine.
3. **Mandatory operator stop.** No fix is landed yet. The operator reads both investigation reports and decides the compiler/workaround branch.
4. **Task 1F** OWC compile fix.
5. **Task 2F** OWC runtime/compiler fix, or the approved workaround path plus a documented compiler defect and repro.
6. **Task 2BI** universal literal-emission blast radius and feasibility investigation.
7. **Mandatory operator stop.** Decide whether to dispatch a second fix task (2BF) or proceed.
8. **Task 2BF** only if the operator authorizes it. The operator has authorized the universal-collection fix for this execution.
9. **Task 3** and later tasks proceed only after the Task 2BI stop is settled.

Only after those stops may the shared UI work and later tasks proceed.

## 7. OWC compile repair

### 7.1 Evidence

Affected apps: `z98drop`, `z98res`, `z98clip`, `z98wall`.

Failure:

```text
C:\WATCOM\H\NT\shellapi.h(933): Error! E1057:
Modifiers disagree with previous definition of 'Shell_NotifyIconA'
```

The generated translation unit sees a hand-written prototype from `sf/src/std_win32_shell.zig` before `<shellapi.h>`. `z98shot` passes because its shell PAL translation unit includes system headers first.

### 7.2 Fix

Change the shared injection in `sf/src/std_win32_shell.zig`:

- On `_WIN32`: include `<shellapi.h>`; do not emit the hand-written `Shell_NotifyIconA` prototype.
- Off-Windows: keep the existing fallback prototype.
- Keep the Zig `extern "stdcall"` ABI unchanged.
- Regenerate headers; never edit generated kit headers.
- Update binding ownership docs and the binding gate so the unconditional spelling cannot return.

### 7.3 Regression

- Generated C header-order assertion for shell users.
- Native and MinGW build/link of a shell consumer.
- Existing `z98shot` shell consumer remains green.
- OWC compile remains operator evidence; no OWC install is required in the environment.

## 8. OWC runtime crash repair and decision gate

### 8.1 Evidence

Existing OWC executables crash at startup with exception `03H`. Disassembly shows `int3` followed by the reported EIP: this is `pal_trap`, not an arbitrary fault.

The likely cause is OWC truncation of C string literals above 65535 bytes. `std_pq_test` contains four SLH-DSA KAT literals of 71328 and 99712 bytes. The PE data contains exactly `length - 65535` bytes for those literals. The generated module initializer decodes the original length, reads past the truncated literal into a NUL, and `hexNibble(0)` underflows under `-fsafe`, calling `pal_trap`.

### 8.2 Investigation first

Task 2I must run the existing handled OWC `.exe` files under Wine and capture:

- exit status, stdout/stderr, Wine crash text;
- the failing address and `int3` proof;
- the generated startup initializer and literal lengths;
- a ladder of every emitted literal above 65535 bytes across affected modules;
- whether the failure is compiler emission, stdlib data exposure, or both.

The investigation must end with one verdict:

- **Compiler fix required:** the general emitter must chunk long C literals.
- **Workaround possible without compiler change:** apply the stdlib-only workaround and document a new compiler defect plus repro for a separate compiler-only fix.
- **Mixed:** both changes are required.

### 8.3 Compiler fix

If required, chunk emitted C string literals in `sf/src/c89_emit.zig` into adjacent C89 literals below 65535 bytes, preferably 4096-byte chunks. C89 concatenates adjacent literals; byte content and ABI do not change. Add a generated-C literal-length gate and a mi_matrix corpus repro.

### 8.4 Workaround path

If the investigation finds a workaround, Task 2F applies the minimal stdlib workaround and must also:

- append a new defect entry to `examples/compiler_defects.md`;
- create a minimal repro under `repro/compiler_defects/`;
- record why the defect is not being fixed in this milestone;
- note that the compiler-only fix is separate.

### 8.5 Defense in depth

- Harden `std_pq_test.hexNibble` and `hexDecode`: validate nibble ranges, return errors, never rely on a fallback subtraction.
- Reduce or lazily decode KAT data so production module init does not decode large test vectors.
- Stop production apps pulling test KAT data through `std_rootca` if practical without breaking existing APIs.
- Add a startup regression that a malformed or truncated KAT cannot trap.

## 9. UI/X repair

### 9.1 Source truth

`gfx.md` is stale. Task 5 re-derives geometry, focus, clean-frame, and text-limit behaviour from `std_gfx.zig`/`std_gfx_pal.zig` and amends the doc before app work.

### 9.2 Shared geometry

- Full-surface `gfxClear` (whole offscreen/back bitmap), never only the grid rectangle.
- Shared `ui_geom` fit helper: `cw/ch` from `gfxCharSize`; `cols/rows` from client area; work-area clamp; minimum 80×25.
- On resize, use actual client grid consistently in PAL, `std_ui`, hit-testing, and apps.
- Undersanded uses letterbox; Gemini/IRC/print use fit.

### 9.3 Theme and colour

- Semantic token→palette mapping in `examples/z98/common/ui_gfx.zig`.
- Default theme: solarized. White remains selectable.
- `bright` (index 15) remains reserved and is not used by app chrome; it stays range-valid.
- Range-check tokens before the PAL; no silent `idx & 15`.
- Theme change forces a full token-grid repaint and checks `gfxSetTheme` success.
- Persist theme/grid settings with `std_state.writeTextState`/`readTextState` in `ui_settings.ini` (theme=solarized|white, cols, rows), not on every keypress.
- Add a CI gate against raw numeric colour indices in draw calls.

### 9.4 Raw input and focus

- Modified keys are delivered as `.key`; only unmodified printable keys become `.char`.
- Ctrl/Alt shortcuts work live; Ctrl+letters must not insert text.
- Wheel coordinates come from the cursor, not `(0,0)`.
- Focus loss/regain preserves the selected widget and caret.
- Tab/Shift+Tab reach `std_ui` unless an app explicitly handles completion.
- Double-click, drag, clipboard and caret follow the shared contracts.

### 9.5 `std_ui` and apps

- Frames/gutters/padding use `UiBackend.rect`.
- Scrollbars are proportional and drive list `top_index`.
- Lists keep the selected row visible; user scroll is preserved; auto-follow only at bottom.
- Edit fields horizontally scroll to keep the caret visible.
- Splitter drag and modal focus trap are implemented once in `std_ui`.
- Apps declare widgets and handle commands; they do not duplicate layout/focus/modal state.

### 9.6 App UX

The known affected set is `z98gem`, `z98irc`, `z98print`, `Undersanded`, and `z9edit` (shared-PAL input regression). The implementation inventory must inspect every kit app and record Undersanded/z9edit separately; if another app imports the shared UI substrate and needs repair, stop for a plan amendment.

- `z98gem`: link click/double-click, keyboard selection-follow, long-line display, bookmark/save UI and feedback, dynamic title, theme wiring, TOFU modal showing host, fingerprint, first-seen and not-after, mismatch hard block.
- `z98irc`: scrollback, scrollbar, PageUp/End, auto-follow, working tabs and splitter, async reconnect/backoff status, send-failure feedback, UTF-8 folding, long-line handling, caret/clipboard, hint row.
- `z98print`: working no-arg picker with URL and printer selection, printer options, TOFU first/expired/mismatch modals, async progress and Cancel-Job, correct layout/labels/errors, solarized theme.
- `Undersanded`: letterbox geometry and full-surface clear.

## 10. Seed and kit

- All compiler/stdlib changes are complete before the single v177 freeze.
- Planned v177 inventory: 112 std files / 111 `std_*.zig` / 17 re-exports / by-path 94 = 82+11+1; **446 fixture dirs** after `stdlib_owc_literal_xmod` (Task 2F) and `stdlib_owc_nameblob_xmod` (Task 2BF). Task 0 re-verifies actual counts before freezing.
- Regenerate the all-milestones kit after v177.
- Update `STD_README.MD`, `README.md`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`, tech docs, and kit cookbook.
- No kit artifacts committed; source-only kit.

## 11. Verification tiers

1. **Investigation evidence:** existing OWC `.exe` under Wine, generated C, PE data, disassembly.
2. **Generated-C evidence:** rebuilt compiler from current `sf/src`; no literals >65535; correct shell header order; local C89/MinGW compile; static import/length gates.
3. **Native stdlib evidence:** focused fixtures, full 446-dir gate, safe gates, crosscheck, emit.
4. **UI evidence:** token/contrast goldens, real PAL event replay under Wine/Xvfb, geometry at 640×480/800×600/1024×768, app picker/TOFU/progress/cancel.
5. **Operator evidence:** OWC compile/run, Win98 hardware, live services.

## 12. Decisions recorded

- Single plan, **one v177 freeze** after all compiler/stdlib work.
- Full UI/X for every affected app; the known affected set is `z98gem`, `z98irc`, `z98print`, `Undersanded`, and `z9edit`; every kit app is inventoried and any additional affected app stops for an amendment.
- Solarized default; theme and grid persistence required.
- Investigation tasks come first; mandatory operator stop before fixes.
- Every post-fix gate rebuilds the work compiler from the current `sf/src`; baseline binaries are not reused after source changes.
- If a workaround is possible, document a new compiler defect and repro; do not hide it in app code.
- OWC compiler is not assumed present; generated-C gates and existing-exe Wine replication are local evidence. OWC/hardware remains operator gate.

## 13. Open questions

None. The operator has approved the scope, ordering, seed strategy, default theme, Undersanded inclusion, and the investigation/repro requirement.
