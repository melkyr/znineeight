# Z98 `zig0` Bootstrap Archive

> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

This directory permanently preserves retired bootstrap-era `zig0` material:
the C++98 bootstrap compiler source, headers, runtime, examples, root
bootstrap documents and scripts, legacy tooling, bootstrap design/reference/
tech-debt/test docs, generated test docs, and bootstrap test trees. Original
relative paths are preserved under `archive/zig0/` so historical references
remain inspectable and traceable.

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

## Caveats Split Mapping

- Unchanged original `docs/reference/Caveats_and_Workarounds.md` bytes are
  preserved at `archive/zig0/docs/reference/Caveats_and_Workarounds.md`
  (sha256 `9eb0039985c0d49fd8bf152ae9dfc5304076cd9b5ee34478ad31360864929dd4`).
- The active `docs/reference/Caveats_and_Workarounds.md` (sha256
  `2e2794f34feb83f3a8a129d3b656514d1cdf8653dd8728d474ab9a902458215f`)
  contains the canonical disclaimer plus all current self-hosted `zig1`
  content: original section 0 (`-fsafe`/`-ffast` runtime safety) and original
  section 1.4 (Pointer Captures, including mutable `for` item capture and
  `error[3078]`). The remaining original sections are `zig0`-era bootstrap
  caveats and remain only in the archived original.
