> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Z98 Caveats and Workarounds

This active document tracks current self-hosted `zig1` caveats and
workarounds. The unchanged original `docs/reference/Caveats_and_Workarounds.md`
bytes are preserved at
`archive/zig0/docs/reference/Caveats_and_Workarounds.md`. Current self-hosted
content retained here is original section 0 (runtime safety) and original
section 1.4 (Pointer Captures, including mutable `for` item capture and
`error[3078]`). The remaining sections of the original are `zig0`-era
bootstrap caveats and remain in the archived original.

## 0. Runtime Safety (`-fsafe` / `-ffast`) — self-hosted `zig1`

**Scope:** this section describes the self-hosted `zig1` compiler, **not** the `zig0` (C++) bootstrap. Retained section 1.4 below also documents current self-hosted `zig1` pointer/mutable-`for` capture behavior; other original sections remain in the archive.

- **Safety flag:** `-fsafe` is the **default**; `-ffast` disables all six runtime checks. The compiler self-build (`scripts/seed/build_from_seed.sh`, `scripts/seed/archive_seed.sh`) passes `-ffast`; user programs default to `-fsafe`, so a user's emitted C differs from the compiler's own emission in this respect.
- **Six runtime checks** (all `-fsafe`-gated): checked cast (`@intCast`), division/modulo by zero, shift count, null-unwrap, index out-of-bounds, and integer overflow (`+`, `-`, `*`, unary `-`). A failed check calls `pal_trap()` (x86 `int 3`; non-x86 `pal_abort()`).
- **Trap semantics (both modes):** `unreachable` and `@panic` now **trap** — they are no longer no-ops. `@panic(msg)` first writes `panic: <msg>\n` to **stderr**, then traps. `std.debug.assert`/`std.debug.panic` also call `pal_trap()`, but their message goes to **stdout**, which is buffered and can be lost before the trap — do not rely on it as a printed abort.
- **`undefined` poison:** user code must treat `undefined` as uninitialized, never as a guaranteed zero. Under `-fsafe`, storage initialized with `undefined` is byte-filled with `0xAA` via `zig_poison_fill` so uninitialized reads are detectable (except `array_type` struct/union literal fields, which keep the explicit `-fsafe` array-field skip when a sibling field initializes the literal); under `-ffast` Z98 omits the poison fill and retains deterministic C89 zero-initialization (`= 0;` / `= {0};` / array zero loops) for reproducibility.
- **Compile-time diagnostics (mode-independent):** `error[3014]` uninitialized variable (opt out with `= undefined`), `error[3015]` ignored error-union result, `error[3003]` missing return / bare `return;` in a non-void function, `error[3016]` `orelse` on a non-optional operand.
- **Arena API:** `std.arena.alloc` returns `ArenaError![*]u8` (`error.OutOfMemory` on exhaustion), so consumers use `try`/`catch` — `orelse` is rejected with `error[3016]`.
- **Adjacent note:** `try` on a *non*-error-union value is still silently typed `void`; this latent gap is **not** guarded.

## 1. Language Limitations

### 1.4 Pointer Captures
**Issue**: Pointer captures remain unsupported in `if`/`while` conditions and `switch` prongs (`if (optional_val) |*p|`, `.a => |*p|` are parse rejects). `for` does support mutable item capture — `for (xs) |*item|` / `for (xs) |*item, index|` / `|*_|` — binding a pointer into the iterable storage (`*T`, or `*const T` for a const element type such as `[]const T`/`*const [N]T`; a const-bound array also yields `*const T`, while a const binding of a mutable slice keeps `*T`); `item.*` and `item.field` write through it while the binding itself stays immutable. Restrictions: a range iterable, a non-variable array value, or an iterable with no resolvable element type rejects `error[3078]`.
**Workaround**: For `if`/`while`/`switch`, use a value capture and then take the address manually, or use an explicit boolean flag and index the original structure. For `for`, use `|*item|` to mutate in place; for the rejected shapes, capture by value and write back through the original binding/index.
