> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# zero_len_array_init_xmod — D28 zero-length array const initializer

**Status:** GREEN corpus fixture for compiler defect **D28** (see
`examples/torrent_example_defects.md`). This is a normal `repro/mi_matrix`
fixture, **not** under `known_excluded`.

## What it does

`main.zig` declares a zero-length array const of a small struct and prints its
`.len` (`0`). GCC/mingw compile and run it cleanly, so the corpus gate passes.

## D28 symptom

Z98 emits a C array typedef of length **1** but an **empty initializer**:

```c
/* zig_special_types.h */
typedef zT_..._Row zT_..._Arr_zT_..._Row[1];

/* main_<hash>.c */
zT_..._Arr_zT_..._Row const zG_..._EMPTY = {  };
```

GCC/mingw accepts `{  }` and zero-fills the single element, so the fixture
builds and prints `0`. **OpenWatcom 1.9 rejects it:**

```text
Error! Initializer list cannot be empty
```

## Exact commands (seed v151)

Compiler: `/tmp/seed151_build/zig1_5_clean`.

```sh
/tmp/seed151_build/zig1_5_clean -fsafe -W -osl \
    --output-dir /tmp/d28fix_repro \
    repro/mi_matrix/zero_len_array_init_xmod/main.zig
sh /tmp/d28fix_repro/build_target.sh linux /tmp/d28fix_repro/main
/tmp/d28fix_repro/main      # prints 0, rc 0
```

The `-ffast` probe form used for the minimal source in the defect ledger is:

```sh
/tmp/seed151_build/zig1_5_clean -ffast \
    --output-dir /tmp/d28probe/out /tmp/d28probe/main.zig
```

Inspect the emitted C to confirm the empty initializer, e.g.:

```sh
grep -n 'const zG_.*EMPTY = {  };' /tmp/d28fix_repro/main_*.c
```

## Why this is off the OWC gate

The hardware gate (OpenWatcom 1.9 / MSVC 6) is the real M16 acceptance bar.
This fixture intentionally runs only on the GCC/mingw corpus path so it pins
the emission (the generated C still has the empty initializer) without adding
an OWC-only failing test to the normal corpus. The shipped Undersanded content
avoids the failure with the example-only workaround (`[1]def.EncounterRow{...}`
plus `EMPTY[0..0]`), which is emitted by `fallback_emit.zig` and used by
`tables_t1.zig`. A compiler-level fix is not authorized here; D28 remains OPEN.
