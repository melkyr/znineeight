> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# days_in_month — Z98 Example

**Status:** OK

**Entry file:** `main.zig`

**Working commit:** `9d029c2e`

**MD5 (`--dump-c89`, seed `zig1_5_clean` v179):** `-fsafe` `da749759ec38c3f1be80e049fb834ee4`, `-ffast` `be0965f81f179df1a799a8ed5ba504cf`

## Build Recipes

### seed zig1_5_clean (Linux build + run) — binding
```bash
mkdir -p /tmp/demo_out
timeout 120 /path/to/zig1_5_clean -fsafe -o /tmp/demo_out examples/z98/days_in_month/main.zig
sh /tmp/demo_out/build_target.sh linux /tmp/demo_out/prog
/tmp/demo_out/prog
```

### seed zig1_5_clean (dump C89) — for the MD5 above
```bash
/path/to/zig1_5_clean -fsafe --dump-c89 examples/z98/days_in_month/main.zig | md5sum
```

## Expected Output
```
(Calendar output, month names show null bytes — display corruption)
```

## Notes
Cosmetic: month name null bytes cause display corruption in calendar output.
[F4 2026-08-08: `std_debug.zig` extern `print` → `std.io.print` wrapper (via local `std.zig`/`std_io.zig`/`std_arena.zig` copies). Runtime output byte-identical to pre-F4.]
