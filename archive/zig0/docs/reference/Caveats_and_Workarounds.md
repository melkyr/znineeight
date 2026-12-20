# Z98 Bootstrap Caveats and Workarounds

This document tracks known limitations, bugs, and recommended workarounds for the Z98 Stage 0 (C++) bootstrap compiler. These are behaviors that differ from modern Zig or represent temporary compromises made to simplify the bootstrap process.

## 0. Runtime Safety (`-fsafe` / `-ffast`) — self-hosted `zig1`

**Scope:** this section describes the self-hosted `zig1` compiler, **not** the `zig0` (C++) bootstrap. Section 1 onward remains the `zig0`-era body.

- **Safety flag:** `-fsafe` is the **default**; `-ffast` disables all six runtime checks. The compiler self-build (`scripts/seed/build_from_seed.sh`, `scripts/seed/archive_seed.sh`) passes `-ffast`; user programs default to `-fsafe`, so a user's emitted C differs from the compiler's own emission in this respect.
- **Six runtime checks** (all `-fsafe`-gated): checked cast (`@intCast`), division/modulo by zero, shift count, null-unwrap, index out-of-bounds, and integer overflow (`+`, `-`, `*`, unary `-`). A failed check calls `pal_trap()` (x86 `int 3`; non-x86 `pal_abort()`).
- **Trap semantics (both modes):** `unreachable` and `@panic` now **trap** — they are no longer no-ops. `@panic(msg)` first writes `panic: <msg>\n` to **stderr**, then traps. `std.debug.assert`/`std.debug.panic` also call `pal_trap()`, but their message goes to **stdout**, which is buffered and can be lost before the trap — do not rely on it as a printed abort.
- **`undefined` poison:** user code must treat `undefined` as uninitialized, never as a guaranteed zero. Under `-fsafe`, storage initialized with `undefined` is byte-filled with `0xAA` via `zig_poison_fill` so uninitialized reads are detectable (except `array_type` struct/union literal fields, which keep the explicit `-fsafe` array-field skip when a sibling field initializes the literal); under `-ffast` Z98 omits the poison fill and retains deterministic C89 zero-initialization (`= 0;` / `= {0};` / array zero loops) for reproducibility.
- **Compile-time diagnostics (mode-independent):** `error[3014]` uninitialized variable (opt out with `= undefined`), `error[3015]` ignored error-union result, `error[3003]` missing return / bare `return;` in a non-void function, `error[3016]` `orelse` on a non-optional operand.
- **Arena API:** `std.arena.alloc` returns `ArenaError![*]u8` (`error.OutOfMemory` on exhaustion), so consumers use `try`/`catch` — `orelse` is rejected with `error[3016]`.
- **Adjacent note:** `try` on a *non*-error-union value is still silently typed `void`; this latent gap is **not** guarded.

## 1. Language Limitations

### 1.1 Global Constant Aggregates
**Issue**: Declaring a `pub const` array of structs or unions with complex nested initializers (e.g., strings, optional types, or tagged union variants) may fail to generate the necessary C89 definitions. The symbol will be referenced in the code but will result in "undefined identifier" errors during linking.
**Workaround**: Use `pub var` for the global variable and initialize it at runtime within a dedicated `init()` function called at the start of `main`.

### 1.1.1 Tagged Union Global Initializers
**Issue**: C89 does not support designated initializers (`.tag = ...`), and union initializers can only set the *first* member. Portably initializing a global tagged union to a non-first variant is impossible in strict C89.
**Workaround**: Use `pub var` and initialize the tagged union at runtime (e.g., in `main` or an `initGlobals()` function).

### 1.2 Strict Type Equality
**Issue**: The Z98 bootstrap compiler follows C89's strict assignment rules. Unlike modern Zig, there is no implicit narrowing for integer literals (e.g., `var x: u8 = 255;` works, but `var x: u8 = my_i32;` fails even if the value is known to fit).
**Workaround**: Use `@intCast(TargetType, expr)` or `@floatCast` for all numeric assignments that are not direct literal initializers.

### 1.3 Switch Expression Exhaustiveness
**Issue**: Every `switch` expression **must** include an `else =>` prong, even if the compiler could theoretically prove that all enum variants or integer ranges are covered.
**Workaround**: Always add an `else` prong to your switch expressions.

### 1.4 Pointer Captures
**Issue**: Pointer captures remain unsupported in `if`/`while` conditions and `switch` prongs (`if (optional_val) |*p|`, `.a => |*p|` are parse rejects). `for` does support mutable item capture — `for (xs) |*item|` / `for (xs) |*item, index|` / `|*_|` — binding a pointer into the iterable storage (`*T`, or `*const T` for a const element type such as `[]const T`/`*const [N]T`; a const-bound array also yields `*const T`, while a const binding of a mutable slice keeps `*T`); `item.*` and `item.field` write through it while the binding itself stays immutable. Restrictions: a range iterable, a non-variable array value, or an iterable with no resolvable element type rejects `error[3078]`.
**Workaround**: For `if`/`while`/`switch`, use a value capture and then take the address manually, or use an explicit boolean flag and index the original structure. For `for`, use `|*item|` to mutate in place; for the rejected shapes, capture by value and write back through the original binding/index.

### 1.5 Slices in Branches
**Issue**: When using an `if` or `switch` as an expression that returns a slice, ensure all branches explicitly produce a slice type.
**Workaround**: The compiler implements "Distributed Coercion" to help, but in complex cases, you may need to wrap the branch result in a synthetic slice or use a temporary variable.

### 1.6 Slice Bounds Expression Complexity
**Issue**: `zig0` cannot resolve inline `@intCast` and arithmetic inside slice bounds (e.g., `items[@intCast(usize, start)..@intCast(usize, start)+@intCast(usize, count)]`). Type checker fails with "type mismatch".
**Workaround**: Pre-compute into local `var` variables: `var s: usize = @intCast(usize, start); var e: usize = s + @intCast(usize, count); result = items[s..e];`

## 2. Code Generation (C89) Caveats

### 2.1 Pointers to Fixed-Size Arrays
**Bug**: The `C89Emitter` incorrectly passes pointers to fixed-size arrays (e.g., `*[800]Cell`) as pointers to the first element (`Cell*`) instead of array pointers (`Cell(*)[800]`).
**Workaround**: Use slices (`[]Cell`) for function arguments instead of pointers to arrays. Slices are the preferred way to pass array data in Z98.

### 2.2 Optional Struct Field Order
**Bug**: In some coercion contexts, the `C89Emitter` may generate `Optional` struct initializers with fields in the wrong order (e.g., `{1, &ptr}` instead of `{&ptr, 1}`).
**Status**: Fixed for `extern "c"` calls. The TypeChecker now automatically coerces arguments to raw pointers at the C boundary. For non-extern contexts, unwrapping before assignment is still recommended if ordering issues persist.

### 2.3 MSVC 6.0 String Limits
**Constraint**: MSVC 6.0 limits string literals to 2048 characters.
**Status**: The `C89Emitter` automatically splits long strings into concatenated chunks (`"..." "..."`) to bypass this limit. No manual workaround is typically required.

## 3. Platform and Runtime

### 3.1 `plat_fd_set` Alignment
**Issue**: The size and alignment of `fd_set` varies by platform. WinSock specifically requires 4-byte alignment for the `fd_set` structure.
**Workaround**: Z98 uses an opaque buffer for `plat_fd_set`. To ensure correct alignment, define it using an array of `u32` (e.g., `data: [128]u32`). This maintains the 512-byte size while forcing 4-byte alignment.

### 3.2 PAL Linkage
**Issue**: The PAL is C++ but the generated code is C.
**Requirement**: All PAL functions intended for use in Zig must be wrapped in `extern "C"` in `src/include/platform.hpp`.

### 3.3 TCO and Arena Exhaustion
**Issue**: While Tail-Call Optimization is supported in the compiler, the `ArenaAllocator` is not automatically reset during TCO loops.
**Workaround**: In long-running recursive loops (like a Lisp REPL), ensure that temporary allocations are minimized or that the loop eventually returns to a caller that can reset the transient arena.
