> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Z98 Examples

This directory contains example programs written in the Z98 Zig subset, demonstrating various features of the Z98 bootstrap compiler.

## Available Examples

### Basic
- `days_in_month/`: Days in each month using a `switch` expression and `@intCast`.
- `hello/`: Standard "Hello World" demonstrating multi-module compilation and runtime integration.
- `prime/`: Prime number calculation demonstrating basic arithmetic and loops.
- `fibonacci/`: Recursive Fibonacci sequence demonstrating recursion.
- `mandelbrot/`: Mandelbrot set ASCII art renderer demonstrating floating-point arithmetic and nested loops.

### Advanced (Milestone 7-11)
- `lzw/`: LZW Compressor/Decompressor demonstrating multi-module compilation, error handling, slices, and defer.
- `heapsort/`: In-place Heapsort algorithm demonstrating arrays and loops.
- `quicksort/`: Quicksort with function pointer comparator, demonstrating many-item pointers and function pointers.
- `sort_strings/`: String sorting demonstrating multi-level pointers (`[*][*]u8`).
- `func_ptr_return/`: Demonstrates functions returning function pointers and indirect calls.

## Running the Examples

Run the shared deterministic compile/run smoke over these examples with a
seed-built `zig1_5_clean`:

```sh
ZIG=/path/to/seed-zig1/zig1_5_clean sh scripts/run_demo_smoke.sh
```

The runner discovers the examples listed above from this file, compiles each
entry with `$ZIG -fsafe`, links through the emitted `build_target.sh linux`
recipe, and runs it twice to check byte-identical stdout. Pass explicit demo
names to smoke a subset. Individual example directories also document their
build recipe in `<example>/README.md`.

## Prerequisites
- A seed-built `zig1_5_clean` (`scripts/seed/build_from_seed.sh`); `zig0` is
  retired and is not used by the smoke runner.
- `gcc` (or any C89-compatible compiler).
