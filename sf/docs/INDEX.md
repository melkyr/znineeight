> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Self-Hosted Compiler Documentation — Index

`sf/docs/` is the single home for self-hosted (`zig1`) documentation. It is
split by the nature of the material:

## Observed implementation — `tech_docs/`

`sf/docs/tech_docs/` records the **observed** implementation: the as-built
pipeline, function cross-references, and subsystem behavior for the current
compiler. Start at [`tech_docs/INDEX.md`](tech_docs/INDEX.md).

## Design intent as first thought — `initial_design/`

`sf/docs/initial_design/` preserves the **design intent as first thought**: the
original p2 design corpus, kept for historical context and comparison with the
as-built docs. Start at [`initial_design/Design_p2.md`](initial_design/Design_p2.md).

- `Design_p2.md`
- `AST_PARSER_p2.md`
- `AST_LIR_Lowering_p2.md`
- `LIR_C89_Emission_p2.md`
- `TYPE_SYSTEM_p2.md`
- `STATIC_ANALYZERS_p2.md`
- `RUNTIME_PAL_p2.md`
- `ERROR_HANDLING_p2.md`
- `TEST_HARNESS_p2.md`
- `Lexer_sf.md`
- `Import_Symbol_reg.md`
- `COMPLEMENT.md`
- `z98_external.md`
- `AI_TASKS_sf.md`

## Operational and user-facing docs — `docs/sf/`

The operational set is split between `docs/sf/`
(`AGENTS.md`, `QUICK_REF.md`, `manuals/`, `Debugging.md`, `docs/sf/std_additions.txt`,
`docs/sf/zig0_zig1_matriuska_bug.md`) and `sf/docs/std_lib/`.

## Archived bootstrap-era documentation — `archive/zig0/`

The zig0-era documents (including `archive/zig0/docs/reference/compilation_model.md`,
`archive/zig0/docs/reference/c89_emission.md`, and all of `archive/zig0/docs/design/`)
are preserved byte-verbatim under `archive/zig0/` so anyone can compare the
bootstrap against `zig1`. They are retired and not active build/test inputs; see
[`archive/zig0/README.md`](../../archive/zig0/README.md).

The living language specification remains
[`docs/reference/Language_Spec_Z98.md`](../../docs/reference/Language_Spec_Z98.md).
