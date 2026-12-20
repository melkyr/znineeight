> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# rogue_mud_upgraded — demo feeds

This directory holds the closeout demo feeds for the upgraded rogue MUD
(single-player entry `main.zig`):

- `canonical_feed.txt` / `canonical_expected.txt` — the Task 1 baseline (`q`;
  boot text only). Output is fully deterministic (md5 `3fb6709e…`).
- `canonical_move_feed.txt` / `canonical_move_expected.txt` — the Task 1
  move baseline (`d`/`l`/`q`; exercises a render + look + quit). Fully
  deterministic (md5 `19a16722…`; Task 11L re-baseline plus the Task 0
  messages-first ordering re-baseline — see below).
- `demo_feed.txt` / `demo_expected.txt` — the Task 5 observable demo surface
  (`i`/`q`). Deterministic; golden is the 3×-verified capture (md5 `ad947e1e…`).

Neither canonical feed contains `i`.

## The `i` info command

`main.zig` registers a local-input prong `'i', 'I' => demoInfo()` in the
single-player input switch. `demoInfo()` (module-level helper next to
`injectInt`) prints a deterministic, layout-only info block (no
position/timing dependence) plus two module-level helper fns it calls:

| Output line | What it demonstrates | Contract |
|---|---|---|
| `off Entity.hp=… off Entity.x=… size Entity=… bits bool=… off Room_t.h=…` | `@offsetOf`/`@sizeOf`/`@bitSizeOf` over `entity_mod.Entity` and `room_mod.Room_t` | recorded actuals (see below) |
| `bitcast(i32,0xFFFFFFFF)=-1` | `@bitCast` of `u32 0xFFFFFFFF` to `i32` | `-1` |
| `container-of=true` | `@fieldParentPtr` over the module-scope `Local{tag:u8,payload:u32}` struct | `true` |
| `render_calls=…` | the cross-module `ui_mod.render_calls` counter (Task 4) | 0 on the demo feed (no render before input) |
| `110` / `20` | `demoRangeClassifier` case-range switches: `(3,'x')` → `1...5`+`'a'...'z'` = `10+100`, `(7,'!')` → `6...9` only = `20` | `110` then `20` |

The `Local` container-of struct is module-scope (not a local struct binding)
because zig1 does not support local struct type declarations (AMENDMENT 3).

Recorded layout actuals for the current build (Task 11L, `bool` 1 byte/align 1):
`off Entity.hp=4 off Entity.x=8 size Entity=12 bits bool=1
off Room_t.h=3`. Field offsets (`hp=4`, `x=8`, `Room_t.h=3`) and `bits bool=1`
match the hand contract; `size Entity=12` matches the hand-computed `12` —
`bool` is now 1 byte/align 1 (Task 11L), and
`EntityType`'s `union(enum)` tag lowers to a `unsigned int`, so the natural
layout is 4(typ) + 2+2(hp/max_hp) + 1+1(x/y) + 1(active bool) = 11, rounded up
to the 4-byte struct alignment = 12. The
compiler is the source of truth; this value is stable 3× and layout-coupled —
regenerate `demo_expected.txt` if the struct layout ever changes.

### Task 11L `canonical_move_expected.txt` re-baseline (operator-approved)

Task 11L made `bool` 1 byte/align 1 (`Entity` 16→12). This moved
`canonical_move_expected.txt` `b3c5b0e1…` → `cf3c82f9…` (deterministic 3×).
**The final rendered 31×60 screen is byte-identical PRE↔POST** — the change is
only a transient single-frame draw-sequence difference in `ui.draw`'s
frame-diff emission (map cell row17/col15 emitted as `#` by the pre-fix
compiler and `?` by the fixed compiler, then overwritten). Evidence recorded
at re-baseline: dungeon generation (tile grid / `room_count`) is byte-identical;
placed entities (count/typ/x/y/active) are identical; raw tile memory at the
differing row is unchanged; the emitted `draw` (`ui_*.c`) and `renderLocal`
(`main_*.c`) differ only in bool type declarations (`int` → `unsigned char`)
and casts, no logic change; and the reconstructed final screen is identical
under both the normal (buffered) run and an unbuffered (`flush.c` LD_PRELOAD)
run. The golden is a whole-file byte gate, so it is re-baselined even though
the visible output is unchanged.

### Task 0 `canonical_move_expected.txt` ordering re-baseline (operator-approved)

Task 0 found the committed `cf3c82f9…` golden predates `ffa277e6`, which changed
`@stdoutWrite` from buffered `fwrite(stdout)` to direct `pal_print_stdout`. The
current source prints its startup messages at `main.zig:41/56/65/93` before the
first render at `:132/:272`, so the current output is messages-first; the old
golden was screen-first. Actual and old expected were both exactly 31071 bytes
with an identical multiset of non-ESC bytes, differing only in ordering; B4
remained `ad947e1e…`. The golden was re-baselined to `19a16722…` as an
ordering-only, not a regression. The closeout gate now pins `19a16722…`.

## Demo feed and golden

`demo_feed.txt` is:

```
i
q
```

The `i` prints the info block above; `q` quits. Its stdout is the original
program's boot bytes (the same 6 lines / 221 bytes as the `q` canonical feed)
followed by the `i` info block — nothing else is printed between boot and the
`q` exit, because both keys are already pending on stdin when the loop starts
(no timeout render fires, so `render_calls` stays 0). Verified: the first
221 bytes of `demo_expected.txt` are byte-identical to
`canonical_expected.txt`.

Determinism: 3× harness runs (`scripts/closeout/run_upgraded.sh
/tmp/fx_subfolder/zig1 examples/z98/rogue_mud_upgraded/main.zig
demo/demo_feed.txt`) produce byte-identical stdout (md5 `ad947e1e…`,
RUNRC=0 each); `demo_expected.txt` is that capture. Unlike the lisp `(address)`
demo, nothing in this demo prints a runtime address, so there is no PIE/ASLR
variance — the golden is a whole-file byte gate.

## Network variant (`net_main.zig` + `net_demo_client.zig`)

`net_main.zig` is a verbatim copy of `main.zig` with exactly ONE delta:
`const MULTIPLAYER_ENABLED: bool = true;` (line 15; the `false` → `true`
flip). Duplicating the file is intentional: the net variant must be a
deterministically-buildable committed entry whose byte output is a committed
golden. `git diff net_main.zig main.zig` shows only that one line.

`main.zig` additionally threads `'i', 'I' => demoInfo()` into the per-client
network byte loop (the `switch (cc)` over each received char, before
`else => {}`), so a networked client's `i` prints the same info block on the
**server's stdout**. `demoInfo()` is shared by both input paths (Task 5); the
net prong adds no new output code. Canonical single-player feeds never send
`i`, so the net-loop addition leaves the two canonical goldens byte-identical.

`net_demo_client.zig` is the committed demo client. It uses the std_net
public API to reach the server's listen socket on 127.0.0.1:4000:
`std_net.init()` then `std_net.createTcpClient(4000)`, sends via
`std_net.send`, drains via `std_net.recv`, and finishes with
`std_net.close()` + `std_net.cleanup()` (grep-0 `@socket`). (The client
was previously patterned on `repro/mi_matrix/net_builtin_test/main.zig`,
which used the `@socketCreate`/`@socketConnect` compiler builtins — the
11 `@socket*` builtins were removed from the compiler in netbind S3, so
the demo client now uses the std_net public API, and `net_builtin_test`
is the negative probe for their clean removal.) It sends a single `i`
byte, drains whatever the server streams, and self-terminates.

`net_demo_expected.txt` is the verified server-stdout golden (md5
`17c95831…`, 359 bytes): the net boot lines (`Welcome to Rogue MUD!`,
`Generating dungeon...`, the two `Random_range error` lines, `Game
started! ...` — note NO `Running in single-player ASCII mode.`, which only the
`false` branch prints) followed by the SAME `i` info block bytes as
`demo_expected.txt` (verified: `demo_expected.txt` minus its single-player
boot line is byte-identical to `net_demo_expected.txt`). No render frames
appear: the server runs with stdin from `/dev/null` (fd0 EOF ⇒ select always
reports it ready ⇒ the periodic-render path never fires), and the client sends
no movement keys.

### Capture procedure (server stdout golden)

The net golden cannot be produced by `run_upgraded.sh` (the server never
exits on its own), so the gate encodes this backgrounded procedure instead.
All socket output lowers to `fwrite(..., stdout)`, which is fully buffered
when stdout is a file — a bare `timeout` kill loses the buffer. Run the
server under `stdbuf`-style unbuffered stdout so the file is populated
live:

```
zig1 --dump-c89   net_main.zig;       # into a fresh server dir (dump + gcc, see run_upgraded.sh)
zig1 --dump-c89   net_demo_client.zig # into a fresh client dir (dump + gcc)
cd <server_dir>
(env LD_PRELOAD=/tmp/netdemo/flush.so timeout -k 2 12 ./prog \
     < /dev/null > server.out 2> server.err &)   # flush.so = 32-bit setvbuf(_IONBF) shim
sleep 0.5
cd <client_dir> && timeout 10 ./prog              # client sends 'i', self-terminates
# allow the server to reach its 12 s timeout; stdout is stable at kill
```

`flush.so` is a 5-line `-m32` shim (`__attribute__((constructor))` calling
`setvbuf(stdout, NULL, _IONBF, 0)`); a bare `timeout`/`kill` otherwise
discards the libc stdout buffer and yields an empty `server.out`.
Determinism: 3× runs produced byte-identical `server.out` (md5 `17c95831…`).
Port 4000 must be free before each run (`connect_ex` returns 111/refused); do
not `pkill` — capture the server PID and `kill` it only after the client
finishes.
