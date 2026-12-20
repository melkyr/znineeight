> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_clipboard_filter_xmod

GREEN fixture for the Task 8 pure clipboard filter:

- `std_shell_clip.MAX_CLIP: usize = 32768`
- `std_shell_clip.filterText(src: []const u8, out: []u8, dropped: *usize) usize`

`std_shell_clip` is target-neutral: it imports neither Windows nor the PAL, so
this fixture runs on Linux. The Windows/Wine fixture `win_m4c_clipboard_xmod`
tests the PAL `clipboardGetText` getter instead.

## Contract

Only bytes 32-126 (printable ANSI), TAB (9), LF (10), and CR (13) are accepted.
Every other byte is dropped and counted through `dropped`. Output is capped at
`MAX_CLIP` (32768) bytes; bytes past the cap are not written and do not change
`dropped`. The return value is the number of bytes written.

## Coverage

- `ansi pass-through ok`: every printable ANSI byte 32-126 round-trips; dropped
  is 0.
- `crlf tab retained ok`: TAB, CR, and LF are retained next to printable bytes;
  dropped is 0.
- `control dropped ok`: NUL, SOH, BEL, VT, FF, US, DEL, and the high bytes 0x80
  and 0xFF are dropped (9 bytes) leaving the 10 printable letters; dropped is 9.
- `cap ok`: a 40000-byte printable source writes exactly 32768 bytes, does not
  write index 32768, and reports dropped 0.
- `empty ok`: empty input writes nothing and drops nothing.
- `clipboard filter ok`: only reached when every check passed (RUNRC=0).

## Commands

Refresh the work lib from the worktree sources first:

```sh
cd /workspace/znineeight/.worktrees/p5-m4c-publish-apps
cp sf/src/std*.zig /tmp/p5m4c_work/lib/
```

Focused (`-ffast` regression harness):

```sh
ZIG=/tmp/p5m4c_work/zig1_5_clean
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_clipboard_filter_xmod
```

Expected: `stdlib_clipboard_filter_xmod ... PASS`, stdout byte-identical to
`expected.txt`, exit code 0.
