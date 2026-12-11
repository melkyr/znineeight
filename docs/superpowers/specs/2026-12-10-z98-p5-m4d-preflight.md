# Z98 P5-M4D — Native Clients Preflight

- **Date:** 2026-12-10 (Task 0 of `docs/superpowers/plans/2026-12-10-z98-p5-m4d-native-clients-plan.md`)
- **Worktree/branch:** `/workspace/znineeight/.worktrees/p5-m4d-native-clients`, `p5/m4d-native-clients`
- **Base commit:** `4d2a7e83eda903260ad534b2e3f69c6321aa57b6` (`docs: add std-examples refactor audit`)
- **Baseline seed:** v174 (`release/seed/zig1-seed.tgz`, seed HEAD `fcc4d429`), fixed point `1a42993a219f5f402bd906503ba814d5`
- **Work compiler:** `/tmp/p5m4d_work/zig1_5_clean`
- **Probes/logs:** `/tmp/p5m4d_*` (not committed)
- **Mode:** docs/probe preflight only; no product code, fixture, or seed artifact changed.

**Verdict: GO.** Every baseline fact named in the plan verifies against the
repo. The `std_gfx` truth corrections are documentation-only. The five named
blockers are real gaps that later tasks consume (no Task 0 STOP).

---

## Step 1 — Baseline (v174)

Build command (exact):

```sh
rm -rf /tmp/p5m4d_work && \
FIXED_POINT_MD5=1a42993a219f5f402bd906503ba814d5 \
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4d_work
```

Log: `/tmp/p5m4d_build.log`. Exit 0.

| Field | Required | Observed |
|---|---|---|
| archive md5 (`release/seed/zig1-seed.tgz`) | `243274194248e40bdca26e8166868a34` | `243274194248e40bdca26e8166868a34` |
| hop1 binary md5 | `1a42993a219f5f402bd906503ba814d5` | `1a42993a219f5f402bd906503ba814d5` |
| hop2 binary md5 | `1a42993a219f5f402bd906503ba814d5` | `1a42993a219f5f402bd906503ba814d5` |
| closure | hop1 == hop2 | `two-hop closure OK` |
| recorded fixed point | match | `recorded fixed point OK` |
| `sf/src` std files | 106 | 106 |
| `sf/src/std_*.zig` | 105 | 105 |
| `std.zig` re-exports | 17 | 17 |
| by-path modules | 88 | 88 (76 public/core + 11 PAL + 1 data) |
| `expected_dirs.txt` pinned dirs (non-comment) | 434 | 434 |

Binding gate: `bash scripts/stdlib/check_win32_bindings.sh` ->
`BINDING GATE OK (106 std files; 88 by-path = 76 public/core + 11 PAL + 1 data)`.
Log: `/tmp/p5m4d_bindings.log`.

### Native example matrix (30/30)

Recipe: `"$ZIG" -ffast -o <out> <entry>` then
`(cd <out> && sh build_target.sh linux prog)`, over the 30-entry list in the
P5-M2 design §14 (`main.zig`, or `<entry>.zig` for `func_ptr_return`,
`mandelbrot`, `quicksort`, `sort_strings`). Log: `/tmp/p5m4d_matrix.txt`.

Result: **30 PASS / 0 FAIL** (`days_in_month`, `fibonacci`,
`func_ptr_return`, `game_of_life`, `heapsort`, `hello`, `json_parser`,
`json_parser_upgraded`, `json_parser_workaround`, `lisp_interpreter`,
`lisp_interpreter_adv`, `lisp_interpreter_curr`, `lisp_interpreter_upgraded`,
`lzw`, `mandelbrot`, `mud_server`, `prime`, `quicksort`, `rogue_mud`,
`rogue_mud_upgraded`, `sort_strings`, `tco_defer`, `tco_factorial`,
`tco_return_try`, `z98time`, `z9gb`, `z9git`, `z9play`, `z9torr`,
`z9zstddecomp`).

---

## Step 2 — `std_gfx` source truth

| Claim | Source | Observed |
|---|---|---|
| `gfxEndFrame` clean skip | `sf/src/std_gfx_pal.zig:1891` | Releases the DDraw DC first; then when `!(frame_dirty or present_forced or first_present)` it increments `clean_skips` and returns `true` with no driver present. |
| `gfxBeginFrame` DC reacquire | `sf/src/std_gfx_pal.zig:1824` | DDraw path calls the offscreen surface's `GetDC` every frame (`endFrame` releases it); GDI path reuses its persistent back-bitmap DC. |
| Focus events exist | `sf/src/std_gfx.zig:39`, `sf/src/std_gfx.zig:182`; `sf/src/std_gfx_pal.zig:2316` | `EventKind.focus_lost`/`focus_gained` (raw kinds 8/9). Focus is polled from the foreground window; `focus_gained` forces the next present, `focus_lost` does not. |
| 95-glyph range | `sf/src/std_gfx_pal.zig:107` | `GLYPH_FIRST=32`, `GLYPH_LAST=126`, `GLYPH_COUNT=95`. |
| `gfxFillRect` one-pixel frame | `sf/src/std_gfx_pal.zig:1984` | Fills `bg`; returns immediately when `fg == bg`; otherwise draws the one-pixel `fg` top/bottom/left/right frame. |
| no `gfxScroll` | `sf/src`, `sf/docs` | No `gfxScroll` symbol exists in v174. |
| memory-mode no color | `sf/src/std_gfx.zig:151`, `:509` | Memory grid stores ASCII bytes only; `fg`/`bg` and `gfxSetTheme` are recorded/no-op and never change memory output. |

---

## Step 3 — `gfx.md`

`sf/docs/std_lib/gfx.md` was corrected to the Step 2 facts: `EventKind` now
lists `focus_lost`/`focus_gained`; the event pump documents polled focus and
the `focus_gained` present force; `gfxBeginFrame` documents per-frame DDraw
`GetDC`; `gfxEndFrame` documents the clean skip; `gfxFillRect` documents the
one-pixel frame only when `fg != bg`; glyph range is labelled 95; the memory
path is documented as ASCII-only/no color; `gfxScroll` is listed absent.

---

## Step 4 — Blockers recorded for later tasks

| # | Blocker | Evidence |
|---|---|---|
| 1 | No peer fingerprint / trust mode | `TlsConfig` (`sf/src/std_tls.zig:605`) has only `hostname, store, rng, now_unix, min_version, max_version, alpn_h2, prefer_chacha20, offer_aes256, offer_pq`; no trust-mode enum or peer-cert fingerprint accessor. `std_x509` exposes chain verification only (`x509VerifyChain`, `:1288`). |
| 2 | No TLS line reader | `std_tls_io` exposes only init/handshake/read/write/close/pending (`sf/src/std_tls_io.zig`); `std_stream` line readers are `FileLineReader` over `std_file` and `SocketLineReader` over a raw socket — none over `TlsIo`. |
| 3 | `Expect: 100-continue` without waiting | `buildRequestHead` unconditionally appends `Expect: 100-continue` (`sf/src/std_http.zig:1053`); `httpRequestBodyOver` (`:1064`) writes the body immediately (`:1070`) and only parses interim `1xx` afterwards. |
| 4 | `std_http1` is server-only | `sf/src/std_http1.zig` is a request tokenizer plus nonblocking response writer (`parseRequest`/`Conn.send`); there is no client-side response parser. |
| 5 | `std_base64` already exists | `sf/src/std_base64.zig` provides RFC 4648 padded `encode`/`decode`/`encodedLen`/`decodedLen`; imported by path, not re-exported (17 re-exports unchanged). |

---

## Step 5 — GO/NO-GO

**GO.** Seed v174 reproduces the recorded fixed point; counts are 106/105/17/88;
`expected_dirs.txt` pins 434 fixtures; the native matrix is 30/30. `gfx.md` is
synced to source truth with no code change. The five blockers are recorded for
the tasks that consume them; no baseline fact required adjustment.
