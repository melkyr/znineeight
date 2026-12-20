> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# mingw_app_libs_missing_xmod

P5-M2 Investigation Task I2. Focused build-origin repro for the **MinGW
under-link** class: compiler-generated Win9x/MinGW scripts carry only the
compiler's generic base libraries, not the app's real Windows DLL dependencies.

- Seed: v160, `/tmp/p5m2_binding_std/zig1_5_clean`
- Build host: `i686-w64-mingw32-gcc` (GCC 12-win32) on Linux
- Dump-only Z98 fixture; not in `scripts/stdlib/expected_dirs.txt`
- Host-corpus neutral: the shell/user32 arm is behind folded `@isWindows()`, so
  the host classifier dump emits no `<shellapi.h>` (see `main.zig`)


## Dump and compile

```sh
rm -rf /tmp/i2_libs && mkdir -p /tmp/i2_libs
/tmp/p5m2_binding_std/zig1_5_clean -osw \
  --output-dir /tmp/i2_libs \
  repro/mi_matrix/mingw_app_libs_missing_xmod/main.zig

cd /tmp/i2_libs
sh build_target.sh mingw prog.exe
```

`build_target.sh` is the compiler-generated MinGW no-CRT script. Its link line
is:

```text
gcc -m32 -nostdlib -Wl,-e,_mainCRTStartup ... -lgcc -lkernel32 -lwinmm
```

Observed link failure: 15 undefined-reference lines, 11 unique symbols:

```text
undefined reference to `_imp__Shell_NotifyIconA@8'
undefined reference to `_imp__RegCreateKeyExA@36'
undefined reference to `_imp__RegSetValueExA@24'
undefined reference to `_imp__RegOpenKeyExA@20'
undefined reference to `_imp__RegDeleteValueA@8'
undefined reference to `_imp__RegCloseKey@4'
undefined reference to `_imp__OpenClipboard@4'
undefined reference to `_imp__EmptyClipboard@0'
undefined reference to `_imp__SetClipboardData@8'
undefined reference to `_imp__CloseClipboard@0'
undefined reference to `_imp__ShellExecuteA@24'
```

The same objects link when the app layer supplies the missing libraries:

```sh

i686-w64-mingw32-gcc -m32 -nostdlib -Wl,-e,_mainCRTStartup \
  -o prog.exe *.o -lgcc -lkernel32 -lwinmm -luser32 -lshell32 -ladvapi32
```

## Classification

This is a **build-origin / ownership** defect, not a Z98 source or ABI defect.
The C is valid; the emitted generic script cannot know the app's DLL policy.
The CRT-linked variant masks it because the MinGW CRT specs implicitly link
user32/advapi32/shell32. The kit's OWC wrapper already relinks with explicit app
libs (`scripts/win32_cross/prepare_p5_all_kit.sh`); the MinGW wrappers do not.

## F2 requirement (frozen in the I2 investigation doc)

The app/kit manifest supplies the complete link library set (and subsystem)
for each app and toolchain; the compiler-generated script remains generic and
is never the authority for app libraries. Both OWC and MinGW final links are
manifest-driven.
