> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project. Z98 represents a specific interpretation of the Zig language, designed to target 1998-era hardware and C89 code generation. As such, it contains intentional differences from the official Zig specification.

# Function Signature Analysis for C89 (Task 153)

## Overview
Standard C89 has specific limitations and conventions regarding function signatures. The Z98 bootstrap compiler implements a signature analysis pass to ensure that Zig function signatures can be portably translated to C89, specifically targeting the MSVC 6.0 environment.

## Supported Signature Patterns

As of Milestone 11, the following are supported in function signatures (parameters and return types):

### 1. Primitive Types
All Z98 primitive types (`i8`-`i64`, `u8`-`u64`, `isize`, `usize`, `f32`, `f64`, `bool`, `void`).

### 2. Pointers and Slices
- **Pointers**: `*T`, `[*]T`, and multi-level pointers (e.g., `**T`) are fully supported.
- **Slices**: `[]T` and `[]const T` are supported. They are passed by value as C structs `{ T* ptr, usize len }`.

### 3. Error Unions and Optionals
- **Error Unions**: `!T` or `ErrorSet!T` are supported. When used as a return type, they allow the use of `try` and `catch` in the caller.
- **Optional Types**: `?T` is supported.
- **Note**: Both are passed/returned by value as C structs. Optional pointers (`?*T`) are automatically optimized to raw C pointers at `extern`/`export` boundaries for ABI compatibility.

### 4. Aggregates
- **Structs**: Supported. Passed by value.
- **Enums**: Supported. Mapped to C enums/integers.
- **Tagged Unions**: Supported. Passed by value.

### 5. Fixed Arrays (structural transport)
- **Internal plain fixed-array returns**: supported. Sema and lifetime analysis keep the array value semantics. For an internal, non-extern, non-export Z98 function, C89 emission maps a plain `[N]T` return to `void` plus a first hidden `Arr_<elem>_<len> *Z98_array_result` parameter; callers pass the address of their result storage, and definitions, forward declarations, fn-pointer typedefs, direct/indirect calls, and same-type tail calls use the same rule. The `Z98_` prefix is compiler-reserved: non-exported user locals/parameters starting with `Z98_` are remangled, while module- and block-scope `export`/`extern` declarations whose names start with `Z98_` reject with level-0 `error[3000]`; accepted `export`/`extern` symbols remain ABI-exact.
- **Optional array returns**: supported as optional-struct-by-value. They use shared payload copies and never a hidden result.
- **Out of scope**: actual `extern` declarations, exported array returns (which need a separate public C ABI ruling), `.unwrap_optional_abi`, and error-union array payloads keep their existing ABI. Array-result field/dereference loads and stores, including async terminal result stores and parent-result loads, copy structurally through the shared dispatcher and do not change async frame layout, parameter sets, or result pointers. No array-returning C prototype and no plain array assignment is emitted on the covered internal paths.

## Rejected Signature Patterns

### 1. Anonymous Aggregates
Functions cannot use anonymous structs/unions/enums in their signatures. All types must be named via `const` assignment.

### 2. Parameter Count Limits
- **Parameter Count**: Functions follow standard C89 parameter limits (at least 31).



## Type Alias Resolution
Signature analysis is performed after type resolution. This means type aliases are fully resolved to their underlying types before validation:
```zig
const MyInt = i32;
fn foo(a: MyInt) void {} // Treated as fn foo(a: i32) - ALLOWED
```

## Array Parameters (C adjustment)
Zig sized arrays (e.g., `[10]i32`) are allowed in function parameters. Sema retains the complete array type (element type and length), including nested arrays, for value semantics and diagnostics; C89 emission adjusts the parameter to a pointer to the element type, as required by the C parameter rule. Array parameters remain immutable and callers keep independent values. There is no blanket `WARN_ARRAY_PARAMETER` for this standard C adjustment, though array-value contexts can still surface unrelated type diagnostics.

## Implementation Details
The signature analysis pass executes after the `TypeChecker` has resolved all types. This allows for precise, type-aware diagnostics.
