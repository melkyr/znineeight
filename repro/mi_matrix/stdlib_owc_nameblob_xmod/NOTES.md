> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_owc_nameblob_xmod

Regression fixture for the Task 2BF universal emitted-C literal bound. Task 2F
chunked `emitCStringLiteralEx`, but two source-derived paths still emitted one
unbounded C string token: the enum/error-set name blob (`emitNameBlob`) and the
generated aggregate-printer field-name labels (`emitAggPrinterDef`). This
fixture forces both paths across the 4096-emitted-byte chunk boundary:

- `Big` is an enum whose printed member (`.a`) is short but whose member-name
  bytes total 4109, so the generated `static const unsigned char z98_etab_N[]`
  blob is one token above 4096 before the fix.
- `LongField` is a struct with one legacy field name of 4109 bytes, so the
  generated aggregate printer's `std_print(" .<field> = ")` label is one token
  of 4114 bytes before the fix.

The long identifiers carry a `zT_` prefix so the reserved-name mangler shortens
the emitted C identifier while the emitted literal keeps the full source name.
That keeps the generated C identifier short (no scratch-buffer pressure) and
the literal long, which is exactly the shape this gate needs.

GREEN contract: deterministic byte-exact stdout (see `expected.txt`; RUNRC=0):

```
e=.a
s=.{ .<the 4109-byte field name> = 7 }
done
```

Pre-2BF (`/tmp/task2f_build/zig1_5_clean`) the companion gate fails:

```
main_CBAEBE8F.c:2: string literal 4109 bytes > 4096
main_CBAEBE8F.c:23: string literal 4114 bytes > 4096
C_STRING_LITERAL_LEN GATE FAILED (limit 4096)
```

Post-2BF every emitted literal token is <=4096 decoded bytes; the blob and the
aggregate label each become adjacent C89 tokens (`4096` + remainder). C89
translation-phase concatenation preserves the exact byte sequence, the name
offsets/lengths, const context, and ABI.

The companion
`scripts/compiler/check_c_string_literal_len.sh` defaults to a 4096-byte token
bound (`--limit N` still overrides it). `run_fixtures.sh` proves the exact
stdout and 3x determinism; `gate_strict_c89.sh` proves the chunked fragments
remain valid C89.

OWC `wcc386` adjacency/truncation remains operator-only evidence (no local
`wcc386`); local proof is the literal-length gate plus the native/MinGW build.
