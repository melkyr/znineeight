> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# mingw_longlong_c89_xmod

P5-M2 Investigation Task I2. Focused build-origin repro for the **`long long`
under `-std=c89 -pedantic`** warning class.

- Seed: v160, `/tmp/p5m2_binding_std/zig1_5_clean`
- Dump-only Z98 fixture; not in `scripts/stdlib/expected_dirs.txt`

## Dump and compile

```sh
rm -rf /tmp/i2_ll && mkdir -p /tmp/i2_ll
/tmp/p5m2_binding_std/zig1_5_clean -osw \
  --output-dir /tmp/i2_ll \
  repro/mi_matrix/mingw_longlong_c89_xmod/main.zig

cd /tmp/i2_ll
i686-w64-mingw32-gcc -std=c89 -pedantic -Wall -I. -c main_*.c
```

Observed (class only; four `-Wlong-long` diagnostics):

```text
zig_compat.h:29:18: warning: ISO C90 does not support 'long long' [-Wlong-long]
zig_compat.h:30:27: warning: ISO C90 does not support 'unsigned long long' [-Wlong-long]
main_*.c:...: warning: use of C99 long long integer constant [-Wlong-long]
main_*.c:...: warning: use of C99 long long integer constant [-Wlong-long]
```

With the documented extension flag:

```sh
i686-w64-mingw32-gcc -std=c89 -pedantic -Wall -Wno-long-long -I. -c main_*.c
```


The `-Wlong-long` diagnostics disappear. No other warning class is suppressed
by this flag; unrelated warnings remain visible and must be triaged separately.

## Classification

`long long` is the only C89-compliant-size 64-bit carrier available to reach
the frozen 32-bit layout (i64/u64/f64 = 8 bytes, align 8). It is a **sanctioned
64-bit extension**, not an accidental dialect leak. The POSIX/MinGW
`build_target.sh` already carries `-Wno-long-long`, but also suppresses
`-Wno-pointer-sign`/`-Wno-implicit-function-declaration`; it is not the F2 app
wrapper. The Windows `.bat` MinGW scripts carry neither suppression, which is
why kit-v1 showed the long-long warnings there.

## F2 requirement (frozen in the I2 investigation doc)

Adopt the exact F2 wrapper line in the I2 investigation doc:
`-std=c89 -O2 -pedantic -Wall -Wno-long-long ... -I.` with `-Wno-long-long` as the only
sanctioned extension. Do not inherit `-Wno-pointer-sign`/
`-Wno-implicit-function-declaration` from `build_target.sh`; do not add `-w`,
`-Wno-everything`, or blanket suppression; other warning classes stay visible
and are classified separately.
