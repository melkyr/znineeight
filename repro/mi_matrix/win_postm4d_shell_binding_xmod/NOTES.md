> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_postm4d_shell_binding_xmod

Purpose: durable regression fixture and generated-C order target for the
post-M4D OWC `Shell_NotifyIconA` declaration-order fix (repair plan Task 1F;
verdict Task 1I). The shared owner `std_win32_shell` must place
`#include <shellapi.h>` before any hand `Shell_NotifyIconA` declaration on
`_WIN32`, and keep the fallback prototype only for non-Windows targets.

- Baseline: post-M4D repair branch, seed v176, fixed point `1a42993a...`
- Compiler: `/tmp/p5post_owc_ui/zig1_5_clean`
- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows-only cross
  fixture.
- Imports `std_shell_pal` so the emitted `std_win32_shell_<hash>.h` header (the
  one carrying the injection) exists.
- Before Task 1F: the header carries only the hand prototype (no
  `<shellapi.h>`), so `scripts/compiler/check_shellapi_order.sh` fails.
- After Task 1F: the header includes `<shellapi.h>` first (Windows) and the
  fallback prototype lives in the non-Windows `#else` branch, so the order
  check passes and the MinGW shell build stays clean.

Generated-header order check:

```sh
bash scripts/compiler/check_shellapi_order.sh /tmp/p5post_owc_ui/zig1_5_clean
```

MinGW shell regression. The work compiler's bundled `lib/` is a build artifact
and may lag `sf/src`; refresh it (rebuild `/tmp/p5post_owc_ui/zig1_5_clean` from
the current sources) or run the dump with `-I sf/src` so this tests the fix, not
a stale copy. Using a wrapper that prepends `-I "$PWD/sf/src"`:

```sh
printf '#!/bin/sh\nexec /tmp/p5post_owc_ui/zig1_5_clean -I %s/sf/src "$@"\n' "$PWD" \
  > /tmp/zig1_sf_wrap
chmod +x /tmp/zig1_sf_wrap
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -ladvapi32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/zig1_sf_wrap \
  repro/mi_matrix/win_postm4d_shell_binding_xmod/main.zig \
  /tmp/p5post_d1f_shell /tmp/p5post_d1f_shell/prog.exe
```

Expected: `XRUNRC=0`; running the PE32 image prints `shell binding ok` and no
`Shell_NotifyIconA` modifier-conflict diagnostic appears.
