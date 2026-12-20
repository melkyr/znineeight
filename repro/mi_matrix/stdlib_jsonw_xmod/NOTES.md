> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_jsonw_xmod

Task 3 fixture for the fixed-buffer JSON writer `sf/src/std_jsonw.zig`.

## Contract

`std_jsonw` writes JSON into a caller-provided buffer with no allocation. It is
imported by path (`@import("std_jsonw.zig")`), not re-exported from `std.zig`.
GREEN contract: deterministic byte-exact stdout `jsonw ok\n` with exit code 0.

Error set (exact): `JsonWriteError = error{ OutputFull, BadState, BadString }`.

- `OutputFull` — the next byte(s) do not fit the caller buffer.
- `BadState` — structural misuse (value with no key, mismatched/unopened
  container, more than one root value, `finish` with no value or an unclosed
  container) and the depth cap (32 containers accepted, the 33rd fails).
- `BadString` — a `str`/`objKey` operand is not valid UTF-8. Valid UTF-8 passes
  through byte-for-byte; no allocation and no normalization.

## API naming note

Z98 reserves the tokens `bool` and `null`; they cannot be used as function
names, and this compiler has neither in-struct methods nor `@"..."` escaped
identifiers. The writer therefore exposes file-scope functions in the module
namespace (the same convention as `std_asn1`/`std_json`): `init`, `objBegin`,
`objKey`, `str`, `int`, `boolValue`, `nullValue`, `raw`, `objEnd`,
`arrayBegin`, `arrayEnd`, `finish`. `boolValue`/`nullValue` are the `bool`/
`null` operations from the brief.

## Covered

- `str` escaping: `"` → `\"`, `\` → `\\`, `\n`/`\t`/`\r`/`\b`/`\f` short
  escapes, other control bytes (0x01, 0x1f) → lowercase `\u00XX`; `/` stays raw.
- Empty string writes `""`; valid UTF-8 (`\xC3\xA9`) passes through unchanged.
- Invalid UTF-8 (`\xff`) returns `BadString`.
- `int`: `0`, `-42`, i64 max (`9223372036854775807`) and i64 min
  (`-9223372036854775808`).
- `boolValue(true/false)` → `true`/`false`; `nullValue` → `null`; `raw` bytes
  are emitted verbatim (here `1.5e3` and `[1,2,3]`).
- Nested object/array with commas and keys; empty nested string; deterministic
  no-whitespace output.
- Depth 32 accepted (finish length 65 for 32 `[` + `0` + 32 `]`); the 33rd
  `arrayBegin` returns `BadState`.
- Buffer-full (`str` in a 4-byte buffer) returns `OutputFull`; a 5-byte buffer
  fits `"abc"` exactly and `finish()` returns length 5.
- Structural misuse: `finish` with no value, `objEnd` at root, `objKey` outside
  an object, and `objEnd` while an array is open all return `BadState`.

## Focused runs

```sh
cd /workspace/znineeight/.worktrees/p5-m4c-publish-apps
cp sf/src/std*.zig /tmp/p5m4c_work/lib/
bash scripts/stdlib/run_fixtures.sh /tmp/p5m4c_work/zig1_5_clean \
  repro/mi_matrix/stdlib_jsonw_xmod
```

RED before `sf/src/std_jsonw.zig` exists (missing module at emit); GREEN once the
module is present. The harness itself runs the program three times and requires
byte-identical stdout; the focused GREEN was also re-run for determinism.
