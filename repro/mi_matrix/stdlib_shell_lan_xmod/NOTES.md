> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_shell_lan_xmod

GREEN fixture for the Task 5 LAN address selection API:

- `std_net.localAddresses(out: *[8]std_net.IpAddr) usize` — reuses the existing
  Winsock 1.1 `gethostname`/`gethostbyname` bindings (libc on Linux); no
  `WSAIoctl`, `WS2_32.DLL`, or `IPHLPAPI.DLL` and no duplicate externs.
- `std_net.lanCandidates(out: *[8]std_net.IpAddr) usize`
- `std_net.selectLanAddress(addrs: []const std_net.IpAddr, override_ip: []const u8, out: []u8) ?[]const u8`
- `std_net.lanAddress(out: []u8, override_ip: []const u8) ?[]const u8`

The LAN API lives in `std_net` (operator ruling), so this fixture imports only
`std_net`; `std_shell` is untouched.

The pure selector uses synthetic `IpAddr` arrays, so the golden is
host-independent. `lanCandidates`/`localAddresses` are asserted for invariants
only (count <= 8, RFC1918-only candidates, no loopback/link-local/0.0.0.0), not
for a fixed local adapter set.

## Coverage

- `loopback-only null ok`: 127/8 only -> null.
- `link-local-only null ok`: 169.254/16 only -> null.
- `zero null ok`: 0.0.0.0 -> null.
- `10.x ok`: 10.1.2.3 selected.
- `172.16-31.x ok`: 172.16.5.6 and 172.31.255.254 selected; 172.15.1.2 is not
  private and returns null.
- `192.168.x ok`: 192.168.1.20 selected.
- `multiple adapters ok`: loopback, 0.0.0.0, and link-local are skipped; the
  first RFC1918 address (192.168.1.20) is selected.
- `dns order ok`: selection preserves enumeration order (192.168.1.20 then
  10.0.0.5; reversed input picks 10.0.0.5).
- `override ok`: a valid INI override wins; loopback, link-local, 0.0.0.0, and
  malformed overrides are rejected and fall back to the private candidate.
- `lan candidates invariants ok`: `lanCandidates` never returns loopback,
  link-local, 0.0.0.0, or a non-RFC1918 address.
- `lan address override ok`: `lanAddress(out, "192.168.50.7")` returns the
  override even when the host enumerates no private adapter.
- `lan address auto ok`: with no override, the result is null exactly when the
  candidate list is empty, otherwise it matches a picker candidate.
- `local addresses invariants ok`: `localAddresses` writes at most 8 entries and
  never an all-zero address.
- `lan ok`: only reached when every check passed (RUNRC=0).

Multiple candidates are surfaced through `lanCandidates` so a caller can show a
picker; `selectLanAddress` itself never returns null while a usable private
candidate exists.

## Commands

Focused (`-ffast` regression harness):

```sh
ZIG=/tmp/p5m4a_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4a_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_shell_lan_xmod
```

Default-mode (`-fsafe`) safety harness:

```sh
bash scripts/stdlib/run_crypto_safe.sh /tmp/p5m4a_work/zig1_5_clean \
  repro/mi_matrix/stdlib_shell_lan_xmod
```

The Windows counterpart is `repro/mi_matrix/win_m4a_lan_xmod` (not pinned in
`expected_dirs.txt`).
