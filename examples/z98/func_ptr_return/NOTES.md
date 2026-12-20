> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# func_ptr_return — Z98 Example

**Status:** OK

**Entry file:** `func_ptr_return.zig`

**Working commit:** `9d029c2e`

**MD5 (`--dump-c89`, seed `zig1_5_clean` v179):** `-fsafe` `241d9afcbe1521a2f95669073deaf74c`, `-ffast` `eef29d2671a4d3e8a0a6bafb442eefb9`

## Build Recipes

### seed zig1_5_clean (Linux build + run) — binding
```bash
mkdir -p /tmp/demo_out
timeout 120 /path/to/zig1_5_clean -fsafe -o /tmp/demo_out examples/z98/func_ptr_return/func_ptr_return.zig
sh /tmp/demo_out/build_target.sh linux /tmp/demo_out/prog
/tmp/demo_out/prog
```

### seed zig1_5_clean (dump C89) — for the MD5 above
```bash
/path/to/zig1_5_clean -fsafe --dump-c89 examples/z98/func_ptr_return/func_ptr_return.zig | md5sum
```

## Expected Output
```
10 + 5 = 15
10 - 5 = 5
```

## Notes
Entry file is `func_ptr_return.zig`, NOT `main.zig`.
[F4 2026-08-08: `__bootstrap_print*` externs → `std.io.print`/`std.io.printInt` (via local `std.zig`/`std_io.zig`/`std_arena.zig` copies).]
