> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D35 — `undefined` non-int struct-literal field emits `field = int temp`

**Defect:** D35 (CLOSED by D35/F8 typed undefined struct/union literal fields;
historical OPEN provenance retained below). Ledger
`examples/compiler_defects.md` → `## D35`.
**Fixed compiler (F8):** `/tmp/z98-f-plan/f8/hop2/zig1_hop2` (self-host fixed
point `21441eaa2970ca2de3a8243bc02f9c0d`, hop2 == hop3).
**Historical baseline compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean`
(md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `main.zig`: `S = struct { a: i32, b: []const u8 }`.
- `main` declares `var s: S = undefined;`, then assigns
  `s = S{ .a = 1, .b = undefined };`, prints `s.a` (`1`) and `\n`.

This is the canonical smallest affected shape from the ledger: a struct-literal
field initialized with `undefined` where the field type is a non-`int` slice.

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean
rm -rf /tmp/d35_dump && mkdir -p /tmp/d35_dump

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d35_undefined_struct_field_xmod
# FAIL repro/mi_matrix/d35_undefined_struct_field_xmod (GCCFAIL)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)

"$ZIG" --check -ffast repro/mi_matrix/d35_undefined_struct_field_xmod/main.zig
# rc=0

"$ZIG" --dump-c89 --output-dir /tmp/d35_dump repro/mi_matrix/d35_undefined_struct_field_xmod/main.zig
# dump rc=0, no diagnostic; emitted main_26AB8832.c contains:
#     int zT_5;
#     ...
#     zig_poison_fill((void*)&zT_5, (unsigned int)sizeof zT_5);
#     zT_2.b = zT_5;           /* slice field = int temp */

gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
  -Wno-implicit-function-declaration -I /tmp/d35_dump \
  -c /tmp/d35_dump/main_26AB8832.c -o /tmp/d35_main.o
# rc=1
# /tmp/d35_dump/main_26AB8832.c:21:14: error: incompatible types when assigning to type 'zT_8F083A69_Slice_zT_0B42B2F8_u' from type 'int'
```

The `-ffast` dump used by `run_fixtures.sh` emits `zT_5 = 0;` instead of
`zig_poison_fill`, but the same `int` temporary is assigned to `zT_2.b`, so gcc
fails with the same incompatible-type error.

Current RED contract: check/dump rc 0 with no diagnostic; gcc rc 1
(`slice = int`).

## Byte-exact GREEN contract

Dump/gcc/build/run rc 0; stdout bytes `1\n`, run rc 0.

`expected.txt`: `1\n`
`expected.rc`: `0\n`

## Ladder

Canonical `S{ .a = 1, .b = undefined }` shape fired on v179 (dump default rc 0
with `zig_poison_fill` on the `int` temp + gcc `slice = int` error; runner
GCCFAIL); no ladder fallback was required.

## F8 GREEN behavior (D35 typed undefined struct/union literal fields)

**Fixed compiler:** `/tmp/z98-f-plan/f8/hop2/zig1_hop2` (self-host fixed point
`21441eaa2970ca2de3a8243bc02f9c0d`, hop2 == hop3; hop1 md5
`a5020355a62490cc60215239ab386d26` is the non-closed intermediate).

`sf/src/lower.zig` `lowerStructInitLoop` resolves the declared field type for
`undefined_literal` initializers across `struct_type`, `tagged_union_type`,
`union_type`, and `packed_union_type`; `TYPE_VOID` skips temp/store (tagged
unions still assign the tag, and `lowerStructInitFieldPost`'s struct branch now
guards `field_type != TYPE_VOID` so non-undefined void side-effect expressions
still evaluate); array-typed fields use the Option A skip across all four
aggregate kinds (tagged unions still assign the tag); all other fields call the
F3-shared `lowerTypedUndefined(self, field_type)` and post-store directly.
Tagged-union payload `.assign_field` carries `.field_name_id = fi_name_id`, and
`lowerRecordFacts` preserves a non-zero `af.field_name_id` for tagged-union
payload bases (fixing duplicate-type variants). `sf/src/c89_emit.zig`
`dceFieldIsArray` now treats only true `array_type` fields as array copies (not
packed structs).

Verified on the fixed-point compiler in both `-ffast` and `-fsafe`:

- Canonical `run_fixtures.sh` PASS (`1\n`, rc 0, 3x deterministic) and
  `run_crypto_safe.sh` PASS (`md5=b026324c6904b2a9cb4b88d6d61c81d1 rc=0`).
- 20 probes under `regress/` (slice, pointer, fnptr, ordinary struct,
  nested/anonymous, local/module/return contexts, optional, error union,
  tuple field, void struct+side-effect+tagged/untagged, unique/duplicate
  tagged unions, untagged slice/array, packed scalar/nested/packed-struct
  field, wide/narrow scalars, array fields, out-of-scope controls):
  check/dump/gcc/GCC `-Werror`/build/run rc 0, 3x deterministic, both modes
  (40/40).
- Emitted C: `-fsafe` full-size `zig_poison_fill` on exact typed non-array
  temps; `-ffast` declaration zeroing (`= 0;`/`= {0};`) on exact types;
  duplicate tagged union writes `.payload.b._0`; untagged union array has no
  `error[3043]`; normal struct packed field has no `(void)` prefix.
- Self-host closure: hop1 `a5020355a62490cc60215239ab386d26`, hop2 == hop3
  `21441eaa2970ca2de3a8243bc02f9c0d`.
- Corpus classification: only `d35_undefined_struct_field_xmod FAIL -> OK`;
  0 frozen-1124 classification movers; 0 ICE/CRASH.
- Operator ruling A authorized expanded emitted-C movers: 6 frozen-1124 C
  movers (`arena_multi_inst_xmod`, `voiddecl_tagprobe_xmod`,
  `voiddecl_xmodtype_xmod`, `capture_prong_str_literal_xmod`,
  `switch_expr_payload_capture_xmod`, `repro/tagged_union_same_type`),
  stdlib/shared movers (`stdlib_tls12_ems_scsv_xmod`,
  `stdlib_json_events_xmod`, `stdlib_json_limits_xmod`,
  `stdlib_tcpip_dns_xmod`, `stdlib_tcpip_tcp_xmod`, `stdlib_tcpip_udp_xmod`,
  `stdlib_wg_handshake_xmod`, `stdlib_wg_transport_xmod`,
  `stdlib_wireguard_cross_xmod`, `stdlib_wireguard_rng_xmod`), and examples
  (`z9dbg`, `z98sky`, `z98up`, `z98wall`). All array-field fixtures remain
  byte-identical in both modes.
- Gates: `gate_lower_depth.sh` PASS (8 pins unchanged),
  `verify_stdlib.sh` 478 PASS + 10/10 crosscheck, `check_emit_support.sh` 9/9,
  `gate_warn_clean.sh` PASS, `gate_compiler_defects.sh` PASS.
- Option D1 docs aligned (safe poison vs fast deterministic zeroing, language
  rule not to rely on `undefined` as zero, Option A array-field exception).
