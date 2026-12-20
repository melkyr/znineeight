> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# mandelbrot — Z98 Example

**Status:** OK

**Entry file:** `mandelbrot.zig`

**Working commit:** `9d029c2e`

**MD5 (`--dump-c89`, seed `zig1_5_clean` v179):** `-fsafe` `79353f90519a8d4f97a3bf48f72b6d56`, `-ffast` `4157c8b6b2ab71f16573860b45ec4c17`

## Build Recipes

### seed zig1_5_clean (Linux build + run) — binding
```bash
mkdir -p /tmp/demo_out
timeout 120 /path/to/zig1_5_clean -fsafe -o /tmp/demo_out examples/z98/mandelbrot/mandelbrot.zig
sh /tmp/demo_out/build_target.sh linux /tmp/demo_out/prog
/tmp/demo_out/prog
```

### seed zig1_5_clean (dump C89) — for the MD5 above
```bash
/path/to/zig1_5_clean -fsafe --dump-c89 examples/z98/mandelbrot/mandelbrot.zig | md5sum
```

## Expected Output
```
(Mandelbrot set ASCII art)
```

## Notes
Entry file is `mandelbrot.zig`, NOT `main.zig`. Single file.
[F4 2026-08-08: `__bootstrap_print` extern → `std.io.print` (via local `std.zig`/`std_io.zig`/`std_arena.zig` copies).]
