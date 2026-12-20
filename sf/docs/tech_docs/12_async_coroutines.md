> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# 12 — Async / Coroutines (`@async*` + `std.async`) [updated: 2026-10-15 — P14 (lookup-index hygiene, Amendment 7): `asyncTempIsGlobalAlias` is a set read of the per-fn alias set built ONCE in `asyncLayoutFrame` and carried on `AsyncFrameLayout` (`alias_flags`/`alias_len`); the dual `saveAllFields`/`reloadAllFields` alias filters are deleted (proven-redundant — no alias temp is ever a param id; see §8). Lookup-only; pins 0/8.] [updated: 2026-10-12 — P9 (structural frame-save rule, WHAT/HOW split): the save/restore SET is decided at the async-construction authorities and carried on the frame layout — `load_global` global aliases are never frame-save members (no by-value slot, no save/restore; `async_frame_layout.zig` `asyncTempIsGlobalAlias` + the `ASYNC_FIELD_LIVE` add skip; `saveAllFields`/`reloadAllFields` save/restore only declared temps); the emitter spells from the carried set; D3/D4 root cause closed — see §8] [updated: 2026-10-09 — D3/D4 FIXED (frame-save `load_global` alias); see §8]

> Covers: `async_analysis.zig`, `async_frame_layout.zig`, `async_state_machine.zig`, `std_async.zig`

## Summary

Z98 implements **cooperative, stackless coroutines** with four builtins and a library module:

| Piece | Location | Role |
|-------|----------|------|
| Suspension analysis | `sf/src/async_analysis.zig` | Program-wide `is_suspending` fixed point + authoritative frame sizes / state widths |
| Frame layout reader | `sf/src/async_frame_layout.zig` | Precise per-function frame layout (step/ctx/state/params/live/hidden tail) |
| State-machine transform | `sf/src/async_state_machine.zig` | Lowers each suspending function to `__Z98Step_<f>`; defines the `Context` header ABI |
| Builtin lowering | `sf/src/lower.zig` (`@asyncFrameSize`, `@asyncInit`, `@asyncResume`, `@asyncSuspend`) | Builtin semantics + `-fsafe` checks |
| Type checking | `sf/src/semantic_analyzer.zig` | Result types + diagnostics 3018/3019/3046 |
| Pipeline wiring | `sf/src/main.zig` (phase A, phase B, emission grouping) | Runs the passes; emits each step in its owning module |
| Scheduler library | `sf/src/std_async.zig` | `Context` / `Task` / `Scheduler` / drive primitives |

There is no `async`/`await` keyword and no `Future(T)` type. Coroutine state is type-erased to
`*void`, and the "event loop" is the ordinary `std.async` library driven from `main` or an
`export fn`. The formal pre-implementation plan lives in
`docs/superpowers/specs/2026-09-13-z98-coroutine-ideas.md` (a tracked verbatim copy of the
untracked `sf/docs/corroutines.txt`); where it differs from the landed surface below, the code is
authoritative.

---

## 1. The `@async*` builtins

| Builtin | Result | Summary |
|---------|--------|---------|
| `@asyncFrameSize(fn)` | integer constant | Byte size of `fn`'s root frame; `fn` must be a known suspending function (`error[3046]`) |
| `@asyncInit(ctx, buf, fn, args)` | `*void` | Initialize a fresh root frame in `buf` for `fn`; returns the frame |
| `@asyncSuspend(data)` | `*void` | Explicit suspension point; only inside a suspending function (`error[3018]`), not in `defer`/`errdefer` (`error[3019]`) |
| `@asyncResume(frame, arg)` | `?*void` | Resume a step; `null` = finished, non-`null` = still suspended |

`@asyncFrameSize` is folded at compile time to the frame size that `asyncFrameSizeRun` computed
(in `sf/src/async_analysis.zig`). The other three lower to raw-byte frame stores/loads and a
function-pointer call (in `sf/src/lower.zig`); the step function is reached through the
generic `__Z98StepFn` type (`?*void (*)(*void, ?*void)`), so the scheduler never stores a
per-function pointer type.

**`@asyncInit`.** It (a) resets the caller-supplied context header (`used = 0` at `ctx+0`, sticky
`oom = 0` at `ctx+2*usize`; the caller's `contextInit` already set `capacity`), (b) zero-fills the
frame, (c) writes the `__Z98Step_<fn>` word at frame offset 0, (d) stores `ctx` at the frame's ctx
offset and `state = 0`, and (e) copies the `args` record **positionally** into `fn`'s parameters.
The result is the frame pointer.

**`-fsafe` bounds check.** When `self.ctx.safe_checks` is set and the frame size is compile-time
known, `@asyncInit` recovers `buf`'s length only if the argument's resolved type is a pointer to a
concrete `[N]u8` array; then it emits `check_trap` kind 7 (trap when `N < frame_size`)
(in `sf/src/lower.zig`). A slice/many-pointer buffer has no compile-time length, so the
check is skipped. `@asyncResume` similarly emits `check_trap` kind 4 (null-unwrap) when the loaded
step word is zero (in `sf/src/lower.zig`). `-ffast` emits neither.

---

## 2. The compiled step machine

A function is **suspending** if its body directly contains `@asyncSuspend` (a seed) or directly
calls a suspending function (propagation). `suspensionAnalysisRun` (in `sf/src/async_analysis.zig`)
builds a dense function index, collects direct-call edges and direct-`@asyncSuspend` seeds over the
AST, then runs a monotone worklist over a CSR reverse index. Mutual recursion is ordinary
propagation, never recursive descent. The result is stored in `ctx.suspending_fns`, keyed
`(module_id << 32) | name_id` (`asyncKey`, in `sf/src/async_analysis.zig`).

Every suspending function is rewritten to a **step** named `__Z98Step_<f>` with the ABI

```zig
fn __Z98Step_<f>(frame: *void, arg: ?*void) ?*void
```

and the original synchronous body is **not** emitted. The step loads its hidden `state`, switches to
the numbered resume segment, and runs to the next suspension or to completion. An explicit
`@asyncSuspend` becomes: save every frame field, store `state = N`, return a non-`null` `?*void`;
the matching resume segment reloads the fields and continues. Returning `null` is terminal
(`asyncTransform`, in `sf/src/async_state_machine.zig`).

**Implicit await.** A direct call to a suspending callee is an implicit await (`emitAwait`,
in `sf/src/async_state_machine.zig`). The caller:
1. loads `ctx` from its own frame and inline-reads `used`/`capacity`/`oom` from the context header;
2. rounds `used` up to 8, checks `used_r + child_frame_size <= capacity`, and on overflow sets the
   sticky `oom` and takes the terminal path;
3. bump-allocates the child at `pool_base + used_r`, writes the callee's step word at child+0,
   stores the child's `ctx`/`state`, and copies the call arguments into the child's param offsets;
4. for a value-returning callee, points the child's hidden `result` at the caller's k-th
   `parent_result` slot;
5. drives the child's step once and yields (returns non-`null`) while the child is suspended; on
   resume it re-drives the child until the child returns `null`, then pops the child frame
   (`used -= child_frame_size`) and delivers the awaited value to the call result.

**Synchronous driver targets.** A suspending function keeps its source name, module, `is_pub`, and
params, plus a minimal synchronous driver (`emitMainDriver`, `sf/src/async_state_machine.zig`) when it
is root `pub fn main` **or** an `export fn` (`isDriverTarget = isRootMain || lf.is_export`, where
`LirFunction.is_export` carries the AST `fn_decl` bit3 `0x08`). The driver declares a local root
buffer and a fixed 256-byte pool (`ASYNC_ROOT_POOL_BYTES`, `sf/src/async_state_machine.zig`),
initializes the context header, frame-inits via the shared `asyncEmitFrameInit` helper (zero-fill →
step word → ctx → state=0 → param copy — the same helper the `@asyncInit` builtin lowering calls),
points the hidden `result` slot at a local buffer for a value-returning target, drives its own step to
completion, and `ret`s the stored value (or `ret_void`s). This keeps the C `int main` wrapper,
direct-call regression fixtures, and the source-named external entry for a suspending `export fn`
working.

---

## 3. Frame layout / step ABI

`asyncLayoutFrame` (in `sf/src/async_frame_layout.zig`) reads the lowered LIR and builds the exact
frame layout. The rows below are in **layout order** (offset order); the `Kind` column is the source
`ASYNC_FIELD_*` numeric value (in `sf/src/async_frame_layout.zig`):

| Order | Kind | Field | Notes |
|-------|------|-------|-------|
| 0 | 4 (`ASYNC_FIELD_STEP`) | `step` | Pointer-sized step word at offset **0** |
| 1 | 0 (`ASYNC_FIELD_CTX`) | `ctx` | Pointer-sized per-task pool pointer |
| 2 | 1 (`ASYNC_FIELD_STATE`) | `state` | `u8` / `u16` / `u32` chosen from the suspension-point count |
| 3 | 2 (`ASYNC_FIELD_PARAM`) | `param` | Each `LirParam`, in order |
| 4 | 3 (`ASYNC_FIELD_LIVE`) | `live` | Hoisted temps live across ≥ 1 suspension, in temp-id order (P9: `load_global` aliases excluded — no by-value slot; the global is their storage) |
| 5 | 5 (`ASYNC_FIELD_CHILD`) | `child` | One `*void` child-frame slot (when the function awaits) |
| 6 | 6 (`ASYNC_FIELD_RESULT`) | `result` | One `*void` slot for the value returned through an await |
| 7 | 7 (`ASYNC_FIELD_PARENT_RESULT`) | `parent_result` | One slot per value-returning implicit await, in program order |

The state width is the single source of truth written by `asyncFrameSizeRun`
(in `sf/src/async_analysis.zig`): `u8` for ≤ 255 suspension points, `u16` for ≤ 65535, else `u32`
(`asyncStateTypeForCount`, in `sf/src/async_analysis.zig`). The Stage-3 transform fails closed with
`ERR_9001_ICE` if the actual LIR count exceeds the chosen width
(in `sf/src/async_state_machine.zig`).

The authoritative frame size is computed by the AST-level conservative pass (it reserves a field for
every reachable AST node) and then padded up to 8 bytes. The precise LIR reader asserts
`precise <= frame_sizes[key]` (ICE otherwise) and reports the padded size
(in `sf/src/async_frame_layout.zig`). **Every frame is 8-byte padded** so consecutive pool
frames stay 8-aligned given an 8-aligned pool base.

---

## 4. Multi-module `__Z98Step_<f>` emission

Each suspending function's step is emitted in its **owning module** (the step's `module_id` equals
the source function's). The pipeline runs in two phases (`sf/src/main.zig`):

- **Phase A (per module):** lower each function; if it is suspending, compute and publish its frame
  layout (`asyncLayoutPublish`), retain the LIR, and do **not** stream the original body.
- **Phase B (after all modules):** transform every retained suspending function. Layouts are
  published before any transform, so a caller declared before its callee still resolves the callee's
  offsets.

Because the synthesized step slots are appended to `lir_slots` **after** the per-module lowering
run, the multi-file emission path stable-groups every slot by owning module id (module ids are
dense: `mods[i].id == i`) before the cursor walk, so each module's `.c`/`.h` carries its own
originals plus its own steps (in `sf/src/main.zig`, the Track-4 S15 fix). The single-file path
emits the whole slot list unchanged.

---

## 5. The `Context` ABI

`std.async.Context` occupies the first 16 bytes of a caller-supplied buffer; the child-frame pool
follows it. On the 32-bit target (`usize` = 4 bytes):

| Offset | Field | Notes |
|--------|-------|-------|
| `0` | `used` | Bump pointer (bytes consumed in the pool) |
| `4` | `capacity` | Usable bytes **after** the 16-byte header |
| `8` | `oom` | Sticky `u8` overflow flag |
| `9..15` | pad | Reserved; the compiler reserves a pointer-sized pad slot at `12..15` |
| `16` | pool base | `pool_base = ctx + HEADER_SIZE` (derived, never stored) |

`HEADER_SIZE = 16` (in `sf/src/std_async.zig`) — not 12 — so `ctx + 16` stays 8-aligned whenever
`ctx` is 8-aligned. Buffers **must** be 8-aligned: back them with a `[K]u64` array (a bare `[N]u8`
is only 1-aligned) and cast to `[]u8`. `contextInit` traps if the buffer is misaligned and sets
`capacity = buf.len - 16` (in `sf/src/std_async.zig`).

`contextAlloc` rounds `used` up to 8 before handing out a frame, checks `aligned + size > capacity`,
and on exhaustion sets `oom` and returns `error.OutOfFrame` — never a crash
(in `sf/src/std_async.zig`). `contextMark` / `contextRelease` bracket a child so it is reclaimed
exactly when it returns. The Stage-3 transform uses the same constants inline (`CTX_USED_OFF = 0`,
`CTX_CAP_OFF = 4`, `CTX_OOM_OFF = 8`, `CTX_POOL_OFF = 16`; in `sf/src/async_state_machine.zig`),
so a compiler-allocated child frame and one allocated by `std.async.contextAlloc` share one ABI.
The root-frame arena for `@asyncInit` targets **must start at `HEADER_SIZE`**, because the first 16
bytes are the `Context` header (aliasing them corrupts frame 0's step word).

---

## 6. `std.async` API

### `Context` / `Task` / `Scheduler`

```zig
pub const TaskState = enum(u8) { ready = 0, running = 1, suspended = 2, done = 3, cancelled = 4 };
pub const FrameError = error{OutOfFrame};

pub const Context = struct { used: usize, capacity: usize, oom: bool };
pub const Task = struct {
    frame: *void, ctx: *Context, state: TaskState, cancel_requested: bool,
    result: *void, arg: *void, waiting_on: *Task, has_waiting_on: bool,
};
pub const Scheduler = struct {
    tasks: [*]*Task, capacity: usize, count: usize, current: usize, in_task: bool,
};
```

`Task` stores **no step pointer**: `tick`/`waitAll` self-dispatch with `@asyncResume(t.frame, t.arg)`,
which loads the hidden step word at frame offset 0 (heterogeneous self-dispatch). `Scheduler.tasks`
is `[*]*Task`, so `addTask` stores the caller's handle — a task can be shared, cancelled, and
removed through the same object. The module also declares the documented step ABI alias
`StepFn = fn(frame: *void, arg: ?*void) ?*void`, but the scheduler never stores or passes one.

### Primitives

| Function | Context | Behavior |
|----------|---------|----------|
| `contextInit(buf) *Context` | any | Place the header at `buf[0..16]`; traps if `buf` is misaligned |
| `contextAlloc(ctx, size)` | any | 8-aligned bump alloc; `error.OutOfFrame` + sticky `oom` on exhaustion |
| `contextMark(ctx)` / `contextRelease(ctx, mark)` | any | LIFO child-frame reclaim |
| `schedulerInit(tasks) Scheduler` | any | Wrap a caller-owned `[]*Task` |
| `addTask(s, t) bool` | any | **Idempotent**: a registered active task returns `false`; a registered settled task is reset in place to `ready` (clearing `cancel_requested`/`has_waiting_on`) and returns `true`; otherwise appended, or `false` when the scheduler is already at `capacity` |
| `removeTask(s, t)` | any non-suspending | Compact `t` out of the scheduler; no-op if absent; does not change `t.state` |
| `tick(s) FrameError!void` | any | Resume every ready/suspended task once; observes `cancel_requested`; skips tasks parked on `waiting_on`; returns `error.OutOfFrame` if a resumed task's pool overflowed |
| `suspend(s, t)` | any | Mark `t` suspended (yield bookkeeping) |
| `suspendUntil(pred: fn() bool) void` | **coroutine-internal** | Model C yield-until: `@asyncSuspend(null)` once per tick until `pred()` returns true; `pred` is a **non-suspending** `fn() bool` invoked indirectly, and the caller must be a suspending function (this function self-seeds as suspending because its body contains `@asyncSuspend`) |
| `awaitTask(s, t)` | **coroutine-internal** | Mark the current task suspended and `waiting_on = t`; `@panic` if `!s.in_task` (non-suspending context) or if the scheduler is empty |
| `waitFor(s, t) FrameError!void` | any non-suspending | Drive `tick` until `t` is settled; `@panic` if `t` is neither registered nor settled |
| `waitAll(s) FrameError!void` | any | Tick until every task is done/cancelled |
| `cancel(s, t)` / `cancelAll(s)` | any | Set `cancel_requested`; observed at the next tick boundary |

**The two wait contexts.** `awaitTask` is the *coroutine-internal* wait: it only parks the currently
running task (guarded by `Scheduler.in_task`, set by `tick` around `@asyncResume`) and is how a
suspending function waits on another task. `waitFor` is the *any-context* drive: it needs no caller
frame and is safe from `main`, an `export fn`, or a helper — but `tick` resumes **every** registered
non-done task, so `waitFor` is only appropriate when the other registered tasks do not block.

### `@asyncInit` coroutine-parameter ABI

`@asyncInit` copies the `args` record **positionally** into `fn`'s parameters, so the record's
fields *are* the coroutine's parameters. Pass a plain `*const void`:

```zig
pub const NpcCoroutineArgs = struct { na: *NpcArgs };
pub fn npcCoroutine(na: *NpcArgs) void { /* ... */ }

const rec = NpcCoroutineArgs{ .na = &args[n] };
task.frame = @asyncInit(ctx, @ptrCast([*]u8, frame), npcCoroutine,
    @ptrCast(*const void, &rec));
```

A `?*const void` cast must **not** be used (a non-scalar optional emits invalid C89); the
non-optional `*const void` coerces into the parameter. `drawToSocketCoroutine(ctx, args)` in
`rogue_mud/ui.zig` is *not* an `@asyncInit` target — it is called directly — and therefore keeps a
normal `(ctx, args)` signature.

---

## 7. Examples

| Entry | File | Shape |
|-------|------|-------|
| E1 NPC AI | `examples/z98/rogue_mud/lib/combat.zig` | `npcCoroutine(na: *NpcArgs)` + `NpcCoroutineArgs{ na }`; `npcStep(na)` then `@asyncSuspend(null)` in `while (true)`; `spawnEnemies` allocates root frames from the **permanent** `async_arena` and `addTask`s them; `updateEnemies(sched)` is `try std.async.tick(sched)` |
| E2 per-client broadcast | `examples/z98/rogue_mud/main.zig` | `clientFrameCoroutine(ctx, cfa: *ClientFrameArgs)` + `ClientFrameCoroutineArgs{ ctx, cfa }`; one long-lived task per client slot, self-gating on `.active`; builds into its **own** `client_cells[i]`; one row per `@asyncSuspend(null)` |
| E3 cross-module lifecycle | `main.zig` / `lib/combat.zig` / `ui.zig` | Tasks are created in `main.zig`/`combat.zig`, scheduled via `std.async`, and cancelled in `main.zig` (`cancel` per client, `cancelAll` on shutdown); each step is emitted in its owning module |
| E4 per-client tasks | `examples/z98/mud_server/main.zig` | `clientCoroutine(cta: *ClientTaskArgs)` + `ClientCoroutineArgs{ cta }`; one non-blocking `recv` + line processing then `@asyncSuspend(null)`; `main` accepts, `@asyncInit`s, `addTask`s; the drive is **readiness-gated** — only `select`-ready sockets are `@asyncResume`d, and a `null` return frees the slot directly (close socket, `is_active=false`, `state=.done`, `removeTask`) with no `waitFor`/`tick` |

**Two rules the examples pin.**
- **Permanent root frames.** A task's root frame must live for the task's whole life. `rogue_mud`
  allocates NPC/client frames from a dedicated `async_arena` (backed by `async_storage`, starting at
  `std.async.HEADER_SIZE`), never from the per-turn `temp_arena` that `sand_reset` reclaims.
- **Per-client buffers.** Each client task needs its own scratch (e.g. `client_cells[i]`); a shared
  buffer would interleave/corrupt between concurrent tasks.

---

## 8. Known limitations / declared residuals

- **Diagnostics.** `@asyncSuspend` outside a suspending function → `error[3018]`; an
  `@asyncInit`/`@asyncResume`/`@asyncSuspend` builtin inside `defer`/`errdefer` → `error[3019]`;
  `@asyncFrameSize` on an unknown/non-suspending function → `error[3046]`; taking the address of a
  suspending function → `error[3017]`.
- **`-fsafe` only.** The `@asyncInit` frame-size bounds check and the `@asyncResume` null-step check
  exist only under `-fsafe`; `-ffast` omits them (bad input is UB).
- **Only driver targets keep a synchronous entry.** A suspending function keeps a synthesized
  synchronous/export entry iff it is root `pub fn main` or an `export fn` (Task 8-F
  `isDriverTarget = isRootMain || lf.is_export`); every other non-`main` suspending function is
  replaced by its `__Z98Step_<f>` and keeps no synchronous entry. A value-returning `export fn`
  driver allocates a local result buffer, points the hidden `result` slot at it, and returns the
  value stored through that slot by the step's terminal `.ret value` path.
- **Root-`main` pool is fixed.** The synthesized `main` driver's child-frame pool is a fixed 256
  bytes (`ASYNC_ROOT_POOL_BYTES`), so a suspending `main` whose implicit awaits need larger child
  frames overflows. Use an explicit task + `std.async` pool for larger needs.
- **`waitFor` drives the whole scheduler.** `tick` resumes every registered non-done task, so
  `waitFor`/`waitAll` are unsuitable when other registered tasks block (e.g. blocking `recv`); the
  `mud_server` completion path therefore frees the slot directly.
- **`removeTask` mid-drive edge.** `removeTask` compacts the tail over the entry and adjusts
  `current`; do not call it for a task a coroutine is currently awaiting. It does not modify the
  task's own state.
- **Single-task scheduler caveats.** `awaitTask` panics on an empty scheduler or from a
  non-suspending context; `Scheduler.in_task` is public by design (Z98 has no private fields), so
  the guard is advisory to in-tree callers.
- **No preemption / threads / `std.Io`.** Coroutines are cooperative and round-robin only; there is
  no typed future (`Future(T)`) because generics are unavailable, and coroutine state is erased to
  `*void`.
- **For-loop array items are by-value copies.** `for (arr) |row|` where the item is itself a fixed
  array copies the row byte-wise (in `sf/src/lower.zig`); this is real Zig `for |row|`
  semantics, so a mutation through `row` does not write back to `arr`. The broader array-to-array
  emission class (for-loop iteration, `*[N]T` element access, multi-dim field stores, array-literal
  init, row store) was closed in Track-4 Task 2g-F.
- **`*T`→`[*]T` at return/call-arg.** This coercion remains tolerated (not promoted to a hard
  `error[3000]`) because the compiler's valid array→pointer idiom (`&arr[0]`) relies on it; it is a
  declared residual from the Track-4 coercion work.
- **FIXED (F3, 2026-10-09) — undeclared frame-save temp for a loop-carried module-global alias
  across a suspension (D3/D4).** A suspending function that takes the address of a **module-global
  struct** and passes it to a suspending call (D3: a field-initialised global; D4: a global assigned
  from a by-value struct-return) used to emit a `saveAllFields` block whose source was a temp the
  emitter never declares. `saveAllFields`/`reloadAllFields` stored the **raw** `fld.temp_id + base`
  (`sf/src/async_state_machine.zig`); the `.load_global` result temp produced by lowering `&g`
  (`sf/src/lower.zig:2264-2268` → `lowerGlobalRef`) is **loop-carried live** when the `&g` sits
  inside a loop, so the frame-layout pass hoisted it as an `ASYNC_FIELD_LIVE` field
  (`sf/src/async_frame_layout.zig:585-623`). The emitter's DCE suppresses that temp's declaration as
  a `load_global` alias and relies on `resolveTempName` → `temp_global_map`, which was populated
  **lazily in block emission order**; the frame save was emitted **before** the defining
  `.load_global`, so substitution missed and the output referenced an undeclared `zT_N`
  (`gcc: 'zT_NNN' undeclared`). D3 and D4 hit the **same site**; the by-value struct-return
  temporary is itself materialised as a declared local in D4 — the undeclared temp is the
  loop-carried `load_global` alias of the global, not the struct-return temp.
  **Fix (one root cause, Plan A):** `emitFunctionBody` (`sf/src/c89_emit.zig`) now
  pre-populates `temp_global_map` for every `.load_global` result in the function **before** any
  body emission, so `resolveTempName` names the global at every reference — including the frame
  save/restore that precedes the defining `.load_global`. The save/restore therefore stores the
  **global by name** exactly as a local is handled (the operator-ruled "name the alias at the save
  site"), and no undeclared `zT_N` is emitted. Repro
  `repro/mi_matrix/async_frame_structret_xmod/` now classifies **OK** and prints `5` at runtime
  (its driver buffers were also sized to clear `@asyncFrameSize(caller)`); the `z9torr` `peerRun`
  in-example patch (module-global `MsgReader` + `&g_reader`) links clean.
- **P9 root cause CLOSED (structural frame-save rule, 2026-10-12).** F3 was the site fix (name the
  alias at the save site). The root cause is the save SET: a `load_global` alias was hoisted as an
  `ASYNC_FIELD_LIVE` field and round-tripped **by value** through the frame — the global copied into
  the frame at every yield and the (stale) frame copy written back into the global at every resume.
  P9 moves the set decision to the async-construction authorities and carries it: a `load_global`
  alias is NEVER a frame-save member (`async_frame_layout.zig` `asyncTempIsGlobalAlias` — the class
  is the lowering-recorded `load_global` def; **no new `lir.zig` record field** needed), the
  `ASYNC_FIELD_LIVE` add skips it (no by-value slot — the global is its storage), and
  `saveAllFields`/`reloadAllFields` (`async_state_machine.zig`) save/restore only declared temps
  (params + private-storage temps). The emitter SPELLS the save/restore from the carried set
  (unchanged LIR spelling); F3's `temp_global_map` pre-walk stays for every other alias reference.
  Expected delta: pins 0/8 (the pin programs carry no live-across alias — pre-edit dump census),
  `z9torr` loses its 9× `SCAN_MAX` save + 9× reload round-trip pairs (its `peerRun` frame relayouts;
  runtime frozen), D3/D4 repro shapes stop copying the global entirely.
- **P14 (lookup-index hygiene, 2026-10-15).** The alias predicate is now a pure **set read**: the
  per-fn alias set (`alias_flags`/`alias_len`, dense byte per temp_id) is computed ONCE in
  `asyncLayoutFrame` (one LIR pass over the `load_global` defs) and carried on `AsyncFrameLayout`;
  `asyncTempIsGlobalAlias` reads it (same result per temp as the retired full-LIR rescan per call).
  The dual `saveAllFields`/`reloadAllFields` generator filters (P9's defense-in-depth) are DELETED —
  proven redundant: the layout's LIVE add already excludes aliases, and no alias temp is ever a
  param id (lower.zig mints params `0..params_count-1` first, then resets `temp_counter` to
  `params_count`; every `load_global` result is a later `nextTemp`, so `result >= params_count` and
  the generators' PARAM+LIVE scope cannot contain one). Zero LIR/emitter-spelling change; pins 0/8.
