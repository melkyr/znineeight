> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98tls on Windows 98 / Win9x — build and operator checklist

`z98tls.exe` is the M4B TLS capability probe. This note is the Win9x
build/run guide and the real-hardware acceptance checklist. Wine results are
evidence only; every hardware line below is **PENDING** until the operator runs
it on a real Win98 machine, and is never recorded as PASS from CI.

## Build (no-CRT Win9x)

Run from the repo root with the v169 seed-built compiler:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m4b_work/zig1_5_clean examples/z98/z98tls/main.zig \
  /tmp/p5m4b_tlsprobe/win /tmp/p5m4b_tlsprobe/z98tls.exe
bash scripts/win32_cross/check_win9x_imports.sh \
  /tmp/p5m4b_tlsprobe/z98tls.exe 9x
```

Expected: `XRUNRC=0` and `IMPORT GATE PASS (9x)`. The PE imports KERNEL32 and
WSOCK32 only; **no MSVCRT.DLL**. Copy `z98tls.exe` and a Z98CA100 store file
(8.3-safe name, e.g. `CA_STORE.BIN`) to the Win98 test directory.

`tests/tier_tls_probe.sh` performs the same cross-build and import gate as
part of its focused run.

## Operator checklist (real Win98)

Run each command from the Win98 command prompt and record the exact output.

1. **PQ offer + classical fallback.** Against a local or operator-approved
   endpoint that selects a classical group:

   ```text
   z98tls.exe --probe <host> --store CA_STORE.BIN
   ```

   Expected success: exit code 0 and exactly four lines
   `version=TLS1.3` (or `TLS1.2`), `group=classical`,
   `cert_sig=<scheme>`, `fallback=true`. A failure prints
   `cert: <Reason>` or `tls: <Name>` and exits 1.

2. **PQ hybrid selection.** Against an endpoint that selects an RFC 10024
   hybrid group:

   ```text
   z98tls.exe --probe <host> --store CA_STORE.BIN
   ```

   Expected: `group=x25519mlkem768` or `group=secp256r1mlkem768` and
   `fallback=false`, plus the negotiated `version` and `cert_sig`.

3. **CI/operator capture.** Run the same probe with `--json`:

   ```text
   z98tls.exe --probe <host> --store CA_STORE.BIN --json
   ```

   Expected: one line of stable JSON
   `{"version":"...","group":"...","cert_sig":"...","fallback":...}` and no
   other output. There is no whitespace variation.

4. **Record.** Record the exact endpoint, `version`, `group`, `cert_sig`,
   `fallback`, exit code, and whether the machine needed `--clock <unix>`
   because of a dead RTC. Do not record a live-endpoint case as PASS from
   Wine; Wine is evidence only.

## Notes

- The probe never prints key material, session keys, or certificates.
- `cert_sig` is the peer authentication scheme
  (`std_tls.peerCertSigAlg()`), not the leaf certificate's X.509 OID.
- `--replay`/`--dump-hello`/`--seed` are test fixture modes. They need no
  network and are what the focused gate exercises.
