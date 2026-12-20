> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Z98 Caveats and Workarounds

This active document tracks known limitations, bugs, and recommended workarounds
for the current self-hosted `zig1` compiler. Retired `zig0` C++98 bootstrap-era
caveats (original sections 1-3) are preserved unchanged in
`archive/zig0/docs/reference/Caveats_and_Workarounds.md`.

## 0. Runtime Safety (`-fsafe` / `-ffast`) — self-hosted `zig1`

**Scope:** this section describes the self-hosted `zig1` compiler, **not** the `zig0` (C++) bootstrap.

- **Safety flag:** `-fsafe` is the **default**; `-ffast` disables all six runtime checks. The compiler self-build (`scripts/seed/build_from_seed.sh`, `scripts/seed/archive_seed.sh`) passes `-ffast`; user programs default to `-fsafe`, so a user's emitted C differs from the compiler's own emission in this respect.
- **Six runtime checks** (all `-fsafe`-gated): checked cast (`@intCast`), division/modulo by zero, shift count, null-unwrap, index out-of-bounds, and integer overflow (`+`, `-`, `*`, unary `-`). A failed check calls `pal_trap()` (x86 `int 3`; non-x86 `pal_abort()`).
- **Trap semantics (both modes):** `unreachable` and `@panic` now **trap** — they are no longer no-ops. `@panic(msg)` first writes `panic: <msg>\n` to **stderr**, then traps. `std.debug.assert`/`std.debug.panic` also call `pal_trap()`, but their message goes to **stdout**, which is buffered and can be lost before the trap — do not rely on it as a printed abort.
- **`undefined` poison:** user code must treat `undefined` as uninitialized, never as a guaranteed zero. Under `-fsafe`, storage initialized with `undefined` is byte-filled with `0xAA` via `zig_poison_fill` so uninitialized reads are detectable (except `array_type` struct/union literal fields, which keep the explicit `-fsafe` array-field skip when a sibling field initializes the literal); under `-ffast` Z98 omits the poison fill and retains deterministic C89 zero-initialization (`= 0;` / `= {0};` / array zero loops) for reproducibility.
- **Compile-time diagnostics (mode-independent):** `error[3014]` uninitialized variable (opt out with `= undefined`), `error[3015]` ignored error-union result, `error[3003]` missing return / bare `return;` in a non-void function, `error[3016]` `orelse` on a non-optional operand.
- **Arena API:** `std.arena.alloc` returns `ArenaError![*]u8` (`error.OutOfMemory` on exhaustion), so consumers use `try`/`catch` — `orelse` is rejected with `error[3016]`.
- **Adjacent note:** `try` on a *non*-error-union value is still silently typed `void`; this latent gap is **not** guarded.
