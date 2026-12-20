> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# mud_server — Z98 Example

**Status:** OK

**Entry file:** `main.zig`

**Working commit:** `eb64fbaf` (Task 41 line-drain fix)

**MD5 (`--dump-c89`, seed `zig1_5_clean` v179):**
- `-fsafe` `28e3cd5059d9fe5a54358a021ab8dafe`
- `-ffast` `38696202fbda482bbc6b080f0b41eace`
(mud_server is NOT an MD5 gate per the operator; runtime behavior is the gate.)

## Build Recipes

### seed zig1_5_clean (Linux build + run) — binding
```bash
mkdir -p /tmp/mud_out
timeout 120 /path/to/zig1_5_clean -fsafe -o /tmp/mud_out examples/z98/mud_server/main.zig
sh /tmp/mud_out/build_target.sh linux /tmp/mud_out/prog
/tmp/mud_out/prog
```

### seed zig1_5_clean (dump C89) — for the MD5s above
```bash
/path/to/zig1_5_clean -fsafe --dump-c89 examples/z98/mud_server/main.zig | md5sum
```

## Expected Output
```
MUD server listening on port 4000
```
(then timeout)

## Canonical demo session
`bash examples/z98/mud_server/demo/session.sh <server_binary> <server_out> <client_out>`
drives `demo/canonical_feed.txt` (`look`, `north`, `quit`) and must match:
- server stdout (`demo/canonical_expected.txt`) md5 `66c8f0abb926cca7baf9a0d1692ab318`
- client stream (`demo/canonical_client_expected.txt`) md5 `93147d0f0bbd983a9d844fea8b7a6fa7`

## Notes
Multi-file: `main.zig` (entry) imports `util.zig`; `std`/`std_net`/`std_arena`
resolve from the seed compiler's `lib/`. `main.zig` uses the emitted `std_net`
socket C (no `net_runtime.c` link) and drains every complete newline-terminated
line already in the per-client buffer before `@asyncSuspend`, preserving
response order and partial-line buffering. Canonical demo outputs are unchanged.
