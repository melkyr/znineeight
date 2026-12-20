> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D28 — zero-length array const

This directory is an index entry only. **Do not duplicate** the fixture: the
durable corpus repro already lives at
`repro/mi_matrix/zero_len_array_init_xmod/`.

That fixture (`main.zig`, `expected.rc` `0`, `expected.txt` `0\n`, `NOTES.md`)
is GCC/mingw-green: it builds, runs, and prints `0`. It still pins the D28
emission defect — the generated C uses a `[1]` array typedef with an empty
initializer (`{  }`). GCC/mingw accept that and zero-fill the single element,
but OpenWatcom 1.9 rejects it with `Initializer list cannot be empty`; that OWC
gate remains the defect.

See `examples/torrent_example_defects.md` D28 and
`repro/mi_matrix/zero_len_array_init_xmod/NOTES.md` for the exact commands,
emitted-C excerpt, and example-only workaround. This task does not fix or
reclassify D28.
