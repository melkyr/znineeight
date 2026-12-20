> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# prime — Z98 Example

**Status:** OK

**Entry file:** `main.zig`

**Working commit:** `9d029c2e`

**MD5 (`--dump-c89`, seed `zig1_5_clean` v179):** `-fsafe` `9bdd0fde260632dddcb5af08a5ea2ce2`, `-ffast` `8d3486fa13411921dec17eaf488f1763`

## Build Recipes

### seed zig1_5_clean (Linux build + run) — binding
```bash
mkdir -p /tmp/demo_out
timeout 120 /path/to/zig1_5_clean -fsafe -o /tmp/demo_out examples/z98/prime/main.zig
sh /tmp/demo_out/build_target.sh linux /tmp/demo_out/prog
/tmp/demo_out/prog
```

### seed zig1_5_clean (dump C89) — for the MD5 above
```bash
/path/to/zig1_5_clean -fsafe --dump-c89 examples/z98/prime/main.zig | md5sum
```

## Expected Output
```
2357
```

## Notes
Primes output.
[F4 2026-08-08: `std_debug.zig` migrated from `__bootstrap_print*` externs to `std.io` (via local `std.zig`/`std_io.zig`/`std_arena.zig` copies).]
