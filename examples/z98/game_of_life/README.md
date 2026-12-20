> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Conway's Game of Life (Z98 Example)

This example implements a console-based version of Conway's Game of Life using the Z98 "Zig subset" language.

## Features Demonstrated
- **Tagged Unions**: Used for the `Cell` state (`Dead`, `Alive`).
- **Switch Captures**: Used to inspect cell states.
- **Braceless Control Flow**: Single-statement `if` and `while` blocks.
- **Enhanced Print Lowering**: Support for `{c}` (character) and `{s}` (string) format specifiers in `std.io.print`.
- **Platform Roots**: Shared simulation in `life.zig`; thin Windows/Linux roots.

## Status
**Working**. The example compiles and runs in 32-bit mode with the seed-built
`zig1_5_clean`. `life.zig` owns the grid, pattern setup, neighbor count, cell
rendering, and `step`; `main.zig` and `main_lin.zig` only own the platform
console-clear call and output loop.

## Linux Support
A Linux-compatible root is provided in `main_lin.zig`. It uses `system("clear")`
and `std.io.sleepMs`; `main.zig` is the Windows root using `system("cls")`.

## Building with zig1

The compiler is self-hosted. A seed build (`scripts/seed/build_from_seed.sh`)
puts `lib/` next to the `zig1` binary, and the compiler searches `<exe-dir>/lib`
automatically. When the binary lives elsewhere, pass the library directory with
`-I lib` (relative to the current directory). On Windows never use `-I /lib`:
that is the drive root, and the compiler reports `cannot find std`.

`-o <dir>` selects the output directory and is required; without it the
compiler emits nothing. Create the directory first.

This example has two separate roots: `main_lin.zig` for Linux and `main.zig`
for Windows (they call different console APIs); both import `life.zig`.

### Linux

```sh
mkdir -p out
/path/to/zig1_5_clean -fsafe -o out main_lin.zig
sh out/build_target.sh
./out/prog
```

### Windows 9x / NT

Run this from the example directory in a Command Prompt. `-osw` selects the
Windows target and emits the batch scripts.

```bat
mkdir out
z1.exe -I lib -osw -o out main.zig
cd out
build_owc_crt.bat
prog.exe
```

`build_owc_crt.bat` (OpenWatcom, static CRT) is the verified path;
`build_target_crt.bat` is the MSVC 6 equivalent (run `VCVARS32.BAT` first);
`build_owc_nocrt.bat` / `build_target_nocrt.bat` are the no-CRT alternates; and
`build_mingw_crt.bat` is the MinGW fallback (needs `msvcrt.dll`). The output is
`out\prog.exe`.

## Dump MD5 (seed `zig1_5_clean` v179)
- `main.zig` — `-fsafe` `3727815208f0f5e51aebe1de922a2cca`, `-ffast` `efc40f8452e624c43d0039a7d1e86ef4`
- `main_lin.zig` — `-fsafe` `861439f4efbff66daa5ddb6490e45c22`, `-ffast` `ef5ad333d46e98253f9e6a35a81a9884`
