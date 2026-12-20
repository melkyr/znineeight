> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project. Z98 represents a specific interpretation of the Zig language, designed to target 1998-era hardware and C89 code generation. As such, it contains intentional differences from the official Zig specification.

# C89 Code Generation Strategy

This document outlines the strategy for emitting C89-compliant code from the Z98 bootstrap compiler.

## 1. Integer Literals

Integer literals are always emitted in **decimal** format to simplify the emitter and ensure consistent output. The original base (hex, octal, binary) from the Zig source code is not preserved.

### 1.1 Mapping Table

The emission of integer literals depends on their resolved Zig type:

| Zig Type | C89 Emission | Example |
|----------|--------------|---------|
| `i32` | Decimal, no suffix | `42` |
| `u32` | Decimal + `U` suffix | `42U` |
| `i64` | Decimal + `i64` suffix | `42i64` |
| `u64` | Decimal + `ui64` suffix | `42ui64` |
| `i8`, `u8` | Decimal, no suffix | `42` |
| `i16`, `u16` | Decimal, no suffix | `42` |
| `usize` | Decimal, no suffix (maps to `unsigned int`) | `42` |
| `isize` | Decimal, no suffix (maps to `int`) | `42` |

### 1.2 Slice Types

Slices (`[]T`) are emitted as C structures. For each unique slice type encountered, the `CBackend` generates a `typedef` and a corresponding constructor helper.

| Zig Type | C89 Representation |
|----------|-------------------|
| `[]i32`  | `Slice_i32` (struct) |
| `[]const u8` | `Slice_const_u8` (struct) |

**Structure Definition:**
```c
typedef struct {
    int* ptr;
    size_t len;
} Slice_i32;
```

### 1.3 64-bit Suffixes and Compatibility

The suffixes `i64` and `ui64` are specific to **MSVC 6.0**. To support other compilers (like GCC or Clang), a compatibility header (`zig_runtime.h`) is provided. This header defines macros to map these suffixes to the standard `LL` and `ULL` suffixes if possible, or provides other mechanisms for compatibility.

Every generated `.c` file should include `zig_runtime.h` at the top.

### 1.2.1 Unified Assignment and Initializers
Standard C89 does not allow array or struct assignment after declaration (e.g., `arr = {1, 2, 3};` is invalid). The Z98 emitter overcomes this by decomposing such assignments into field-by-field or element-by-element assignments.

- **Simple L-values**: If the target is a variable, it is assigned directly.
- **Complex L-values**: If the target is a dereference or array access, the emitter evaluates its address into a temporary pointer (e.g., `T* __tmp = &complex_lval;`) and performs assignments through that pointer (`(*__tmp).field = value;`). This ensures side-effectful expressions are only evaluated once.

### 1.3 C89 Compatibility Layer (`zig_compat.h`)

All generated C files include `zig_runtime.h`, which incorporates `zig_compat.h`. This header provides a unified abstraction for:
- **Fixed-width types**: Maps Zig types like `i64` and `u64` to their C89 equivalents (e.g., `__int64` on MSVC 6.0).
- **Boolean types**: Provides `bool`, `true`, and `false` for strict C89 compilers.
- **Inline keyword**: Defines `ZIG_INLINE` to handle compiler-specific inline syntax or lack thereof.
- **`ZIG_UNUSED`**: Macros for suppressing "unused variable" or "unused label" warnings.

### 1.4 `noreturn` Type

The `noreturn` type is used for expressions that never produce a value (diverge). In C89 emission, `noreturn` is mapped to `void` for function return types, but it is primarily used for static analysis.

### 1.4 The Compatibility Header (`zig_runtime.h`)

The `zig_runtime.h` header serves several purposes:
- **Portable Typedefs**: Defines `i8`, `u8`, `i16`, `u16`, `i32`, `u32`, `i64`, `u64`, `usize`, and `isize` in a way that is compatible with both MSVC 6.0 and modern compilers in C89 mode.
- **64-bit Literal Suffixes**: Provides macros for `i64` and `ui64` suffixes. On MSVC, these are used directly. On other compilers, they are mapped to `LL` and `ULL` via the preprocessor.
- **Runtime Safety**: Contains the `__bootstrap_panic` handler and checked numeric conversion helpers (like `__bootstrap_i32_from_u64`).
- **Debugging**: Provides `__bootstrap_print(const char*)` for string output and `__bootstrap_print_int(i32)` for integer output.
- **Sign-Correct IO**: Runtime IO helpers (`__bootstrap_print`, `__bootstrap_write`) use `const char*` to avoid signedness warnings with string literals.

## 2. Float Literals

Float literals are emitted using `sprintf` with the `%.15g` format specifier to ensure full precision for `double` values while maintaining a concise representation.

### 2.1 Mapping Table

| Zig Type | C89 Emission | Example |
|----------|--------------|---------|
| `f32`    | Decimal + `f` suffix | `3.14f` |
| `f64`    | Decimal, no suffix | `3.14` |

### 2.2 Formatting Rules

- **Whole Numbers**: To ensure C treats a literal as a float, if the generated string lacks a decimal point (`.`) or an exponent (`e`), a `.0` suffix is automatically appended (e.g., `2.0`).
- **Hexadecimal Floats**: Zig's hexadecimal floating-point literals are converted to their decimal equivalents during emission, as MSVC 6.0 does not support hex floats.
- **Scientific Notation**: Large or small values are automatically emitted in scientific notation by `sprintf` when appropriate.

## 3. String Literals

String literals are emitted wrapped in double quotes (`"`).

### 3.1 Escaping Rules

The decoded string content from the AST is re-encoded into C89-compliant syntax.

- **Symbolic Escapes**: Standard C89 symbolic escapes are used for common control characters:
  - `\a`, `\b`, `\f`, `\n`, `\r`, `\t`, `\v`, `\\`, `\"`.
- **Octal Escapes**: For any other non-printable character (ASCII 0-31 and 127) or byte values outside the printable ASCII range (32-126), a three-digit zero-padded octal escape is used (e.g., `\033` for ESC).
- **Printable ASCII**: Characters in the range 32-126 (inclusive) are emitted directly, except for the double quote (`"`) and backslash (`\`), which are escaped.

### 3.2 MSVC 6.0 Limitations

MSVC 6.0 has a limit of approximately 2048 characters for a single string literal. The bootstrap compiler currently does not automatically split long strings into multiple concatenated literals. Avoid using extremely long string literals in the Stage 1 compiler source.

## 4. Character Literals

Character literals are emitted wrapped in single quotes (`'`).

### 4.1 Escaping Rules

Character literals use the same escaping logic as string literals, with the following difference:
- The single quote character (`'`) is escaped (`\'`), while the double quote (`"`) is emitted directly.

Only ASCII codepoints (0-127) are supported in character literals during the bootstrap phase.

## 5. Rationale

- **Decimal-only emission**: Simplifies the internal implementation of the emitter and avoids the need to store the original literal format in the AST.
- **MSVC-first suffixes**: Prioritizes the primary target for bootstrapping (MSVC 6.0) while providing a path for cross-platform testing via the compatibility header.
- **Type-based emission**: Using the resolved type instead of raw lexer flags ensures consistency with the rest of the semantic analysis phase.
- **Octal escapes for non-printable characters**: Ensures maximum portability across C89 compilers, as hex escapes were not standardized until C90/C99.

## 6. Global Variables

Global variables are emitted at file scope.

### 6.1 Visibility and Linkage

- **`pub` symbols**: Emitted without the `static` keyword, giving them external linkage.
- **Private symbols**: Emitted with the `static` keyword, limiting their scope to the current translation unit.

### 6.2 Initializers

All global variables must have constant initializers. The bootstrap compiler rejects non-constant initializers at code generation time if they were not already caught by the semantic analyzer.

### 6.3 Name Mangling

Global identifiers are sanitized to avoid C89 keywords and reserved names (using a `z_` prefix). They are also truncated to 31 characters to ensure compatibility with MSVC 6.0 and other strict C89 compilers.

### 6.4 Enum Constants

Enum constants are **constant-folded** to their integer values during type checking. This avoids ordering issues in the generated C code where a global variable might be defined before its enum type. Consequently, the emitted C code for an enum initialization will use the literal integer value rather than the mangled name (e.g., `0` instead of `Color_Red`).

### 6.5 Struct and Array Initializers

Global struct and array initializers are emitted as positional C-style initializers (e.g., `{1, 2, 3}`). The emitter ensures that fields are emitted in the order they were declared in the Zig struct definition.

### 6.6 Anonymous Containers Rejection

To maintain simplicity and avoid generating synthetic names, the bootstrap compiler **rejects anonymous structs, unions, or enums** when used directly in a variable declaration (e.g., `var s: struct { x: i32 } = ...`). All such types must be defined using a named `const` declaration (e.g., `const S = struct { x: i32 }; var s: S = ...`).

## 7. Code Generation Examples

This section provides examples of Zig source code and the corresponding C89 code generated by the bootstrap compiler.

### 7.1 Global Variables and Constants

**Zig Source:**
```zig
pub const pi: f32 = 3.14159;
var counter: i32 = 0;
pub var global_ptr: *const i32 = &counter;
```

**Generated C89:**
```c
const float pi = 3.14159f;
static int counter = 0;
const int* global_ptr = &counter;
```

### 7.2 Structs and Initializers

**Zig Source:**
```zig
const Point = struct {
    x: i32,
    y: i32,
};

pub var origin: Point = .{ .x = 0, .y = 0 };
```

**Generated C89:**
```c
struct Point {
    int x;
    int y;
};

struct Point origin = {0, 0};
```

### 7.3 Enums and Constant Folding

**Zig Source:**
```zig
const Color = enum {
    Red,
    Green,
    Blue,
};

pub var current_color: Color = Color.Green;
```

**Generated C89:**
```c
enum Color {
    Color_Red = 0,
    Color_Green = 1,
    Color_Blue = 2
};
typedef enum Color Color;

enum Color current_color = 1;
```
*(Note: `Color.Green` is constant-folded to its integer value `1` during emission.)*

### 7.4 Arrays

**Zig Source:**
```zig
pub var data: [3]u8 = .{ ._0 = 1, ._1 = 2, ._2 = 3 };
```

**Generated C89:**
```c
unsigned char data[3] = {1, 2, 3};
```

## 8. Local Variables

Local variables are emitted within C functions or compound statements.

### 8.1 Declaration Splitting

In C89, all declarations must appear at the top of a block, before any statements. To support Zig's flexible variable declaration placement, the bootstrap compiler uses a two-pass emission strategy for blocks:

1. **Pass 1**: The emitter scans the block's statements for any variable declarations and emits them at the top of the C block.
2. **Pass 2**: The emitter then emits all statements in order. If a variable declaration had an initializer, it is emitted as an assignment statement at the point where it appeared in the Zig source.

### 8.2 `const` Handling

For local variables, the `const` qualifier is always **dropped** in the generated C code. Since Zig has already enforced `const` correctness during semantic analysis, the C compiler does not need to re-enforce it. This simplifies the declaration-splitting logic, as an assignment to a `const` variable (which happens during Pass 2) would be illegal in C.

### 8.3 `undefined` Initialization

If a local variable is initialized with `undefined` in Zig, its declaration is emitted, and the initializer depends on the safety mode. User code must treat `undefined` as uninitialized and must not rely on it being zero. Under `-fsafe` (**default**) a `zig_poison_fill((void*)&x, N)` call (byte-exact `0xAA`) is emitted so an uninitialized read is visible (for `array_type` struct/union literal fields, the explicit array-field skip remains: the field is not separately poisoned when a sibling field initializes the literal). Under `-ffast` Z98 omits `zig_poison_fill` and retains deterministic C89 zero-initialization — `= 0;` for scalar temps, `= {0};` for aggregate temps, and typed array zero loops — for reproducibility, rather than leaving raw uninitialized C stack variables.

### 8.4 Scoping and Uniquification

Zig allows shadowing of variables in nested blocks. C89 has block-level scoping for names, but the bootstrap compiler simplifies this by using a **single `CVariableAllocator` per function**.

Every local variable within a function is given a unique C name by appending a numeric suffix (e.g., `x`, `x_1`, `x_2`) if a name collision occurs. This ensures that even shadowed variables in Zig have distinct names in the generated C, avoiding any potential name conflict issues.

## 9. Functions

Function declarations and definitions are emitted as standard C89 constructs.

### 9.1 Signature Emission

- **Return Types**: Emitted before the function name. `void` is used for functions with no return value.
- **Parameters**: Emitted within parentheses. If a function has no parameters, `(void)` is emitted to be C89-compliant.
- **Parameter Names**: Parameter names are uniquified and sanitized using the `CVariableAllocator` for each function.

### 9.2 Linkage and Visibility

The emitter determines the C linkage based on Zig keywords:

| Zig Construct | C89 Linkage | Notes |
|---------------|-------------|-------|
| `pub fn foo() {}` | External (no `static`) | Accessible from other translation units. |
| `export fn foo() {}` | External (no `static`) | Same as `pub` in bootstrap phase. |
| `fn foo() {}` | Internal (`static`) | Limited to the current translation unit. |
| `extern fn foo();` | External (`extern` prefix) | Prototype only, no body allowed. |

### 9.3 Name Mangling

Function names follow the global name mangling rules:
- **Keyword Avoidance**: Conflicting names (e.g., `register`, `int`) are prefixed with `z_`.
- **Length Limit**: Truncated to 31 characters for MSVC 6.0 compatibility.
- **Uniquification**: Suffixes are added to resolve collisions within the file.

### 9.4 Body Emission

Function bodies are emitted as a compound statement (`{ ... }`). The emitter uses a **two-pass block emission** strategy (see Section 8.1) to ensure all local variable declarations appear at the top of the block, satisfying C89 requirements.

### 9.5 Restrictions and Rejections

- **Array Return Types**: Sema/lifetime accept fixed arrays as values, so they are not rejected. C89 has no array value return: for an internal, non-extern, non-export plain `[N]T` return the emitter writes `void` plus a first hidden `Arr_<elem>_<len> *Z98_array_result` parameter and uses one shared array-copy dispatcher for return stores, array-result `.load`/`.load_field`/`.store`, direct/indirect calls, and same-type tail calls; definitions, forward declarations, and fn-pointer typedefs agree. The `Z98_` prefix is compiler-reserved: non-exported locals/parameters starting with `Z98_` are remangled, module- and block-scope `export`/`extern` names starting with `Z98_` reject with level-0 `error[3000]`, and all accepted `export`/`extern` names remain ABI-exact.
- **Optional array returns**: stay optional-struct-by-value; payload wrap/unwrap copy via the shared dispatcher and never use the hidden result. `.unwrap_optional_abi` remains pointer-only.
- **Array transport exclusions**: actual `extern` declarations, exported array returns (separate public C ABI ruling required), and error-union array payloads keep their existing ABI. Array-result field/dereference loads and stores, including async local/field/nested transport, copy structurally through the shared dispatcher without changing async frame layout, parameter sets, or result pointers. Covered paths emit no array-returning C prototype and no plain array assignment; existing non-array and `.assign` C stays byte-identical.
- **Extern with Body**: `extern fn` declarations must end with a semicolon and cannot have a body.
- **Calling Conventions**: `cdecl` is the language default (`extern "c"`/`"cdecl"` is byte-identical to no string); `stdcall` is supported on `extern` declarations and function-pointer types. The emitter spells the convention explicitly in `zig_compat.h` macros: `Z98_STDCALL` on stdcall externs and `FS_...` fn-pointer typedefs, and `Z98_CDECL` on every bare/cdecl `FP_...` fn-pointer typedef on every target (empty off Windows; `__cdecl` for MSVC/Watcom; `__attribute__((cdecl))` otherwise). This keeps OWC, whose default is `__watcall`, on cdecl for indirect calls. A Windows-target `stdcall` **extern call** whose original name is in the exhaustive Win32 provider map emits the direct header call (`CreateFileA(args)`) only when its exact declaring header (`windows.h`, `mmsystem.h`, or `winsock.h`, or a platform prelude that provides it under `_WIN32`) is visible in the call-site module's import closure; header-less or unmapped externs keep the `((FS_...)name)` cast. The OS header remains the sole declaration source; no second convention-bearing prototype is emitted, and `func_ref` values stay on the cast path. Unknown conventions are `error[3045]`; variadic `stdcall` is `error[3012]`.

## 10. Binary Operators

The bootstrap compiler maps Zig binary operators directly to their C89 equivalents.

### 10.1 Mapping Table

| Zig Operator | C89 Operator | Notes |
|--------------|--------------|-------|
| `+`, `-`, `*`, `/`, `%` | `+`, `-`, `*`, `/`, `%` | Arithmetic |
| `==`, `!=`, `<`, `>`, `<=`, `>=` | `==`, `!=`, `<`, `>`, `<=`, `>=` | Comparison |
| `and` | `&&` | Logical AND |
| `or` | `||` | Logical OR |
| `&`, `|`, `^`, `<<`, `>>` | `&`, `|`, `^`, `<<`, `>>` | Bitwise |
| `+=`, `-=`, `*=`, `/=`, `%=` | `+=`, `-=`, `*=`, `/=`, `%=` | Arithmetic compound assignment |
| `&=`, `|=`, `^=`, `<<=`, `>>=` | `&=`, `|=`, `^=`, `<<=`, `>>=` | Bitwise compound assignment |
| `+%`, `-%`, `*%` | `+`, `-`, `*` | Wrapping operators map to standard arithmetic |

### 10.2 Precedence and Parentheses

The bootstrap parser correctly handles Zig's operator precedence rules during AST construction. Parentheses in the Zig source are preserved as `NODE_PAREN_EXPR` in the AST. The emitter simply outputs the expressions in the order they appear in the AST, relying on either the AST structure or explicit parentheses to maintain correct evaluation order in the generated C code.

### 10.3 Logical Operators Short-circuiting

Zig's `and` and `or` operators map to C's `&&` and `||`, both of which exhibit the same short-circuiting behavior.

## 11. Unary Operators

The bootstrap compiler maps Zig unary operators to their C89 prefix equivalents.

### 11.1 Mapping Table

| Zig Operator | C89 Operator | Notes |
|--------------|--------------|-------|
| `-x`         | `-x`         | Arithmetic negation |
| `!x`         | `!x`         | Logical NOT |
| `~x`         | `~x`         | Bitwise NOT |
| `&x`         | `&x`         | Address-of |
| `x.*`        | `*x`         | Dereference (mapped to C89 prefix `*`) |
| `+x`         | `+x`         | Unary plus |

### 11.2 Slicing Syntax

Slicing expressions `base[start..end]` are emitted as calls to static inline helper functions generated by the backend.

| Zig Syntax | C89 Emission |
|------------|--------------|
| `arr[0..5]`| `slice_i32(&arr[0], 5)` |
| `s[1..]`   | `slice_i32(s.ptr + 1, s.len - 1)` |

### 11.3 Dereference Syntax

Zig uses the postfix operator `.*` for pointer dereference (e.g., `ptr.*`). The bootstrap compiler translates this into the standard C89 prefix dereference operator `*` (e.g., `*ptr`).

## 12. Member Access

Zig's dot operator (`.`) for member access is mapped to either the C dot operator (`.`) or the arrow operator (`->`), depending on whether the base expression is a pointer.

### 12.1 Auto-dereference

The bootstrap compiler implements Zig's auto-dereference for single-level pointers to structs or unions.

| Zig Syntax | Base Type | C89 Emission |
|------------|-----------|--------------|
| `s.field`  | `struct S` | `s.field`    |
| `p.field`  | `*struct S`| `p->field`    |
| `u.field`  | `union U`  | `u.field`    |

### 12.2 Parentheses for Low-Precedence Bases

In C, postfix operators (including `.` and `->`) have higher precedence than unary operators (like `*` and `&`). To maintain Zig's semantics, the bootstrap compiler automatically adds parentheses around the base expression if it has lower precedence in C.

| Zig Syntax | C89 Emission | Reason |
|------------|--------------|--------|
| `ptr.*.f`  | `(*ptr).f`   | Base is a dereference (unary `*`) |
| `(&s).f`   | `(&s)->f`    | Base is an address-of (unary `&`) |
| `a.b.c`    | `a.b.c`      | Base is level 1 (no parens) |
| `arr[0].f` | `arr[0].f`   | Base is level 1 (no parens) |

### 12.3 Enum Member Access

Enum member access in Zig (e.g., `Color.Red`) is handled by the `TypeChecker` using constant folding. However, if the emitter encounters an enum member access (e.g., in some contexts where folding didn't happen or for test compatibility), it emits the mangled name.

| Zig Syntax | C89 Emission |
|------------|--------------|
| `Color.Red`| `Color_Red`   |

## 13. Array Indexing

Zig's array indexing syntax `arr[index]` is mapped directly to C array indexing, with special handling for pointers to arrays to ensure correct semantics in C.

### 13.1 Basic Indexing

For standard arrays, the mapping is one-to-one.

| Zig Syntax | C89 Emission | Note |
|------------|--------------|------|
| `arr[i]`   | `arr[i]`     | `arr` is `[N]T` |
| `matrix[i][j]` | `matrix[i][j]` | `matrix` is `[M][N]T` |

### 13.2 Pointer to Array Indexing

In Zig, a pointer to an array can be indexed directly (e.g., `ptr[i]` where `ptr` is `*[N]T`). In C, indexing a pointer to an array (`T (*ptr)[N]`) would result in an array of type `T[N]`. To get the element, the pointer must be dereferenced first.

| Zig Syntax | C89 Emission | Note |
|------------|--------------|------|
| `ptr[i]`   | `(*ptr)[i]`  | `ptr` is `*[N]T` |
| `s[i]`     | `s.ptr[i]`   | `s` is `[]T` (slice) |

### 13.3 Compile-time Bounds Checking

The bootstrap compiler performs compile-time bounds checking when the index is a constant expression.

| Zig Syntax | Result |
|------------|--------|
| `arr[5]` (size 5) | Compile Error: Array index 5 is out of bounds |
| `arr[-1]` | Compile Error: Array index -1 is out of bounds |

### 13.4 Multi-dimensional Arrays

Multi-dimensional arrays are emitted using standard C nested array syntax.

| Zig Type | C89 Declaration |
|----------|-----------------|
| `[3][4]i32` | `int arr[3][4]` |
| `*[5]u8`   | `unsigned char (*ptr)[5]` |

## 14. Control Flow

### 14.1 If Statements

Zig `if` statements are mapped to C `if` statements. Braces are always emitted for both `then` and `else` blocks to ensure clarity and avoid dangling `else` issues in generated code.

| Zig Syntax | C89 Emission |
|------------|--------------|
| `if (c) { a(); }` | `if (c) { a(); }` |
| `if (c) { a(); } else { b(); }` | `if (c) { a(); } else { b(); }` |
| `if (c) { a(); } else if (d) { b(); }` | `if (c) { a(); } else if (d) { b(); }` |

### 14.2 While Loops

Zig `while` loops are mapped to C `while` loops.

#### 14.2.1 Unused Continue Labels
To reduce compiler warnings (`-Wunused-label`) in the generated C code, `C89Emitter` tracks whether a `continue` statement actually occurs within each loop. The continue label (e.g., `__loop_1_continue: ;`) is only emitted at the end of the loop body if it is actually used by a `goto` from an `emitContinue` call.

| Zig Syntax | C89 Emission |
|------------|--------------|
| `while (c) { a(); }` | `while (c) { a(); }` |

Zig's `break` and `continue` statements map directly to C's `break` and `continue`.

### 14.3 Return Statements

Zig `return` statements map directly to C `return`.

| Zig Syntax | C89 Emission |
|------------|--------------|
| `return;`  | `return;`    |
| `return x;`| `return x;`   |

### 14.4 Switch Expressions

Switch expressions are "lifted" into C89 `switch` statements using a temporary variable to hold the result.

```c
T __switch_result;
switch (condition) {
    case 1: __switch_result = val1; break;
    case 2: __switch_result = val2; break;
    default: __switch_result = else_val; break;
}
// Use __switch_result
```

#### 14.4.1 Divergent Prongs

If a switch prong contains a control flow statement (`return`, `break`, `continue`) or `unreachable`, the assignment to the result temporary is skipped for that prong.

```c
T __switch_result;
switch (condition) {
    case 1: __switch_result = 10; break;
    case 2: return 20; break; // No assignment
    default: __bootstrap_panic(...); break; // No assignment
}
```

To avoid double semicolons in the generated C code, the emitter carefully manages the output of control flow expressions when they are used in switch prongs or as expression statements.

### 14.5 Blocks as Expressions

Blocks that end in an expression (without a semicolon) are supported in switch prongs and as the right-hand side of assignments. They are emitted as C compound statements, with the final expression assigned to the target variable.

```c
__switch_result = {
    int y = 5;
    y + 5 // Yields 10
};
```
*(Note: The emitter translates this into valid C89 by either lifting or using the two-pass block strategy.)*

## 15. Built-ins and Casts

### 15.1 Pointer Cast (@ptrCast)

`@ptrCast(T, expr)` is emitted as a standard C-style cast.

| Zig Syntax | C89 Emission |
|------------|--------------|
| `@ptrCast(*i32, p)` | `(int*)p` |

### 15.2 Numeric Casts (@intCast, @floatCast)

Numeric casts are handled differently depending on whether they can be resolved at compile-time and whether the conversion is safe.

- **Compile-time**: Constant-folded into a raw literal by the `TypeChecker`.
- **Safe Widening**: If the destination type can represent all values of the source type, a direct C-style cast is emitted.
    - For integers: same signedness and destination size >= source size.
    - For floats: destination size >= source size.
- **Unsafe / Runtime**: Otherwise, it is emitted as a call to a checked conversion helper in the runtime library.

| Zig Case | Zig Syntax | C89 Emission |
|----------|------------|--------------|
| Safe Widening | `@intCast(i64, my_i32)` | `(__int64)my_i32` |
| Narrowing | `@intCast(i32, my_i64)` | `__bootstrap_i32_from_i64(my_i64)` |
| Signed Mismatch | `@intCast(u32, my_i32)` | `__bootstrap_u32_from_i32(my_i32)` |
| Float Widening | `@floatCast(f64, my_f32)` | `(double)my_f32` |
| Float Narrowing | `@floatCast(f32, my_f64)` | `(float)my_f64` |

*(Note: `@floatCast` is not runtime-checked (spec §4); both directions are a direct C-style cast, and narrowing may lose precision. The bootstrap-era `__bootstrap_f32_from_f64` helper is a no-op and is not emitted.)*

*(Note: Runtime helpers are defined in `zig_runtime.h` as `static` functions and use Zig primitive names in their identifiers.)*

## 16. Multi-Module and Header Support

The bootstrap compiler supports multi-file projects by generating paired `.c` and `.h` files for each Zig module.

### 16.1 Header Files (.h)

Generated header files contain public interfaces and declarations intended for use by other modules.

- **Include Guards**: Every header file uses standard `#ifndef`/`#define`/`#endif` guards based on the module name (e.g., `ZIG_MODULE_UTILS_H`).
- **Standard Include**: All headers automatically include `zig_runtime.h` to ensure primitive types are available.
- **Public Types**: `pub const T = struct { ... };` declarations are emitted as full struct/union/enum definitions in the header.
- **Public Prototypes**: `pub fn` declarations are emitted as function prototypes.
- **Public Variables**: `pub var` declarations are emitted as `extern` declarations.

### 16.2 Source Files (.c)

Generated source files contain implementations and private declarations.

- **Module Header**: Every source file includes its own corresponding header file (e.g., `utils.c` includes `utils.h`).
- **Import Mapping**: Zig `@import("foo.zig")` statements are translated into C `#include "foo.h"` directives.
- **Visibility**: Symbols not marked as `pub` are emitted with the `static` keyword to ensure they are private to the translation unit.
- **Private Types**: Types not marked as `pub` are defined only within the `.c` file.

### 16.3 Namespacing

To avoid collisions across multiple files, all global symbols (functions, variables, and named types) are mangled with a module-based prefix.

| Zig Symbol | Module | C89 Name |
|------------|--------|----------|
| `Point`    | `utils`| `z_utils_Point` |
| `add`      | `math` | `z_math_add` |
| `main`     | `main` | `int main(int argc, char* argv[])` |

The `C89Emitter` ensures that references to symbols from imported modules use these mangled names. For example, a call to `utils.add()` in `main.zig` will be emitted as `z_utils_add()` in `main.c`.

### 16.4 Emission Order
To support recursive types and avoid "incomplete type" errors in C89, headers emit named aggregates (structs, unions, enums) in topological dependency order. Special types (slices, error unions, optionals) that depend on these aggregates are emitted lazily after the underlying types are fully defined. This ensures that any struct used by value (e.g., as a payload in an error union) is a complete type at the point of the error union's definition.

### 16.5 Extern Linkage
Symbols marked as `extern` (e.g., `extern fn __bootstrap_print(...)`) skip the module-based name mangling. This allows Zig code to interface directly with existing C symbols or runtime helpers defined in `zig_runtime.h`. A mapped Windows-target stdcall extern call becomes a direct call only when its exact declaring header is visible in the call-site module's import closure; otherwise the emitter keeps the `((FS_...)name)` cast, preserving the header as the sole prototype source.
