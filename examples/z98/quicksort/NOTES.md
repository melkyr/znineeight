> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# quicksort — Z98 Example

**Status:** OK

**Entry file:** `quicksort.zig`

**Working commit:** `9d029c2e`

**MD5 (`--dump-c89`, seed `zig1_5_clean` v179):** `-fsafe` `ebd0ba91adb6924e2bdf8a3f0954a57f`, `-ffast` `a99bd5db623bde23b25fc9f49ed655ac`

## Build Recipes

### seed zig1_5_clean (Linux build + run) — binding
```bash
mkdir -p /tmp/demo_out
timeout 120 /path/to/zig1_5_clean -fsafe -o /tmp/demo_out examples/z98/quicksort/quicksort.zig
sh /tmp/demo_out/build_target.sh linux /tmp/demo_out/prog
/tmp/demo_out/prog
```

### seed zig1_5_clean (dump C89) — for the MD5 above
```bash
/path/to/zig1_5_clean -fsafe --dump-c89 examples/z98/quicksort/quicksort.zig | md5sum
```

## Expected Output
```
Original: 3 1 4 1 5 9 2 6 5 3
Sorted (ascending): 1 1 2 3 3 4 5 5 6 9
Sorted (descending): 9 6 5 5 4 3 3 2 1 1
```

## Notes
Entry file is `quicksort.zig`, NOT `main.zig`.
[F4 2026-08-08: `__bootstrap_print*` externs → `std.io.print`/`std.io.printInt` (via local `std.zig`/`std_io.zig`/`std_arena.zig` copies).]
