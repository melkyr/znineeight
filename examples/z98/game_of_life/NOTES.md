> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# game_of_life — Z98 Example

**Status:** OK

**Entry files:** `main.zig` (Windows root), `main_lin.zig` (Linux root); shared
simulation in `life.zig`

**Working commit:** `eb64fbaf` (Task 41 extraction)

**MD5 (`--dump-c89`, seed `zig1_5_clean` v179):**
- `main.zig` — `-fsafe` `3727815208f0f5e51aebe1de922a2cca`, `-ffast` `efc40f8452e624c43d0039a7d1e86ef4`
- `main_lin.zig` — `-fsafe` `861439f4efbff66daa5ddb6490e45c22`, `-ffast` `ef5ad333d46e98253f9e6a35a81a9884`
- `life.zig` — `-fsafe` `9348628ab789d57b734a65239e501276`, `-ffast` `6de1f5ea153b55d54ccdf85a0e68a66b`

## Build Recipes

### seed zig1_5_clean (Linux build + run) — binding
```bash
mkdir -p /tmp/gol_out
timeout 120 /path/to/zig1_5_clean -fsafe -o /tmp/gol_out examples/z98/game_of_life/main_lin.zig
sh /tmp/gol_out/build_target.sh linux /tmp/gol_out/prog
/tmp/gol_out/prog
```

### seed zig1_5_clean (Windows root)
```bash
mkdir -p /tmp/gol_win
timeout 120 /path/to/zig1_5_clean -osw -o /tmp/gol_win examples/z98/game_of_life/main.zig
```

### seed zig1_5_clean (dump C89) — for the MD5s above
```bash
/path/to/zig1_5_clean -fsafe --dump-c89 examples/z98/game_of_life/main.zig | md5sum
/path/to/zig1_5_clean -fsafe --dump-c89 examples/z98/game_of_life/main_lin.zig | md5sum
```

## Expected Output
```
(Glider pattern ASCII art across generations 0..99)
```
A 100-generation run takes ~10s (`sleepMs(100)` per generation).

## Notes
Multi-file: `life.zig` owns `Cell`, the grid dimensions, pattern setup, neighbor
count, cell rendering, and `step`; `main.zig`/`main_lin.zig` are thin
platform-specific roots. `main.zig` uses `system("cls")` (ignore `cls: not found`
on stderr); `main_lin.zig` uses `system("clear")` (its escape bytes appear in
captured stdout, hence the different stdout md5).
