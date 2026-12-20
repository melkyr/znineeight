# Z98 `zig0` Bootstrap Archive

> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

This directory permanently preserves retired bootstrap-era `zig0` material:
the C++98 bootstrap compiler source, headers, runtime, examples, root
bootstrap documents and scripts, and legacy tooling. Original relative paths
are preserved under `archive/zig0/` so historical references remain
inspectable and traceable.

## Bootstrap Timeline

- Bootstrap era start: **2025-12-07**
- Bootstrap era end (retired): **2026-04-27**

The current compiler is the self-hosted `zig1` implementation under `sf/src/`,
rebuilt from committed seed v183, with active scripts under
`scripts/{seed,stdlib,compiler,corpus,win32_cross}` and active examples under
`examples/z98/`.

## Retired Status / No Active Build Warning

**Nothing in `archive/zig0/` is an active build, test, or release input.**
The `zig0` C++98 bootstrap is retired. Do not build, run, or source archived
scripts, do not include archived headers or runtime files, and do not add new
active references to archived paths. The archived files are preserved as
immutable historical originals; their bytes must not be edited. Active
equivalents live in `sf/src/`, `examples/z98/`, and the current `scripts/`
tiers.

## Inspection Guidance

- Use `archive/zig0/MANIFEST.md` as the authoritative index: it records the
  old path, archive path, category, evidence, and SHA-256 before/after for
  every archived file.
- Files keep their original repository-relative paths beneath
  `archive/zig0/` (for example, an old `src/bootstrap/foo.cpp` is now at
  `archive/zig0/src/bootstrap/foo.cpp`).
- Read archived files and use git history for provenance; do not execute
  archived scripts or treat archived examples, docs, or build files as
  supported workflows.
- Active documentation may link to `archive/zig0/...` as a historical pointer
  only. Active code, scripts, gates, tiers, and fixtures must not depend on
  archived locations.
- Historical `docs/superpowers/{plans,specs,reviews}` records remain in place
  and are not modified by archiving.
