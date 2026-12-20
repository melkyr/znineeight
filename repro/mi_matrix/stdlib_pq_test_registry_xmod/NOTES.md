> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_pq_test_registry_xmod

GREEN fixture for `sf/src/std_pq_test.zig` (Task 0A, M4B PQ TLS plan). The
module is the committed PQ test-vector registry: it owns the `PqKat` record
(`name` / `input` / `expected` byte slices) and five accessors
(`shakeKats`, `mlkemKats`, `mldsaKats`, `slhdsaKats`, `hybridKats`) that return
`[]const PqKat`. It is pure — no imports, no allocation, no algorithm code —
and is intentionally NOT re-exported from `sf/src/std.zig`, so the baseline 17
re-exports and the by-path `85 = 73 + 11 + 1` count stay unchanged.

Task 0A creates the registry with EMPTY slices. Later KAT tasks (SHAKE,
ML-KEM, ML-DSA, SLH-DSA, hybrid, PQ roots) append their vectors to this module
in the same commit as their fixture; the plan's final gate asserts the
populated accessors are non-empty. Empty slices are therefore correct here.

This fixture asserts, for each accessor:

- the returned slice is deterministic (two independent calls yield the same
  length and byte-identical `name` / `input` / `expected` for every entry);
- no `name` is duplicated within a set.

Task 3 adds the malformed-vector contract to the same fixture: `hexDecode`
rejects an invalid hex nibble, a truncated source, and a wrong decoded length
with a clean `HexDecodeStatus` (never a trap), while `hexNibble` returns `0xFF`
for any non-hex byte. Valid decodes still return `ok` plus the decoded length.
The fixture also exercises the lazy-decode path: the KAT bytes are decoded on
first accessor use rather than in module init, so the accessor results must
remain deterministic across repeated calls.

It intentionally does NOT require non-empty sets, so it stays GREEN while the
registry is still being populated. Any inconsistency increments `g_fail` and
calls `@panic`.

RUNRC=0. Stdout is byte-exact (`expected.txt`, `pq registry ok`); the success
line is printed only when `g_fail == 0`.
