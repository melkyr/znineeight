> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_json_limits_xmod

GREEN fixture for `sf/src/std_json.zig` (design §7.12) fixed caps and malformed
syntax. It pins:

- Depth cap 64. A chain of 64 nested arrays yields exactly 64 `array_begin`,
  64 `array_end`, and `done`; a chain of 65 nested arrays returns `TooDeep` on
  the 65th opening, before any value is consumed.
- Node cap 100_000. A complete array whose tree has exactly 100_000 value nodes
  (one `array_begin` + 99_999 numbers) parses; an array that would reach node
  100_001 (one `array_begin` + 100_000 numbers) returns `TooManyNodes` before
  the 100_000th number is consumed.
- Malformed/truncated/trailing input returns `BadSyntax`: `[1,]`,
  `{"a" 1}`, `{"a":1 "b":2}`, `[1 2]`, leading-zero `01`, `+1`, `tru`,
  bad escape `"\x"`, unterminated string, trailing-comma object, mismatched
  `[}`, trailing bytes after `null`, and empty input.

Node definition: one JSON value, i.e. every scalar and every container at its
opening. Object keys are structural and are not counted as separate nodes. This
is the same definition documented in `stdlib_json_events_xmod`.

RUNRC=0. Stdout is byte-exact (`expected.txt`); structural mismatches call
`@panic`, and only `g_fail == 0` reaches the final `limits ok` line.
