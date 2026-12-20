> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_json_events_xmod

GREEN fixture for `sf/src/std_json.zig` (design §7.12). It drives one document
through the iterative event stream and prints every `JsonEvent` on its own line,
then asserts the two failure paths required by the task brief:

- all event kinds: `object_begin`, `key`, `string`, `number`, `array_begin`,
  `array_end`, `boolean` (true and false), `null_value`, `object_end`, `done`;
- an escaped string (`\/`, `\u00e9`) decoded from the arena;
- a UTF-16 surrogate pair (`\ud83d\ude00`) decoded to its 4-byte UTF-8 scalar;
- a raw (unescaped) UTF-8 string returned as the exact input bytes, checked with
  `std_utf8`-compatible scalar arithmetic (0xC3 0xA9);
- quote/backslash escapes (`\"`, `\\`);
- truncated input `{"a":` and an unterminated string both report `BadSyntax`.

The parser's definition of a "node" is one JSON value (every scalar and every
container at its opening); object keys are structural and are not counted. The
node cap and depth cap are pinned in `stdlib_json_limits_xmod`.

RUNRC=0. Stdout is byte-exact (`expected.txt`); any structural mismatch calls
`@panic`, and only `g_fail == 0` reaches the final `events ok` line.
