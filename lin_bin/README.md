# lin_bin - Win98 handoff folder

This folder is for operator testing. It is git-ignored.

Current contents:

- `p5m4_kit/` — source kit (seed v174) for z98view, z98wall, z98res,
  z98drop, z98arch, z98sky, z98up, z98clip, qrtool, z98tls, tls_demo, and
  z98zip (z98zip optional)
- `cookbook.md` — step-by-step test instructions

No zip files. No prebuilt EXEs. No UnderSanded kit; that was already tested.

The P5-M4A apps decode JPEG/PNG at the screen target (scaled JPEG IDCT or PNG
row downscale), keep the 2,000,000-pixel output cap and the 24,000,000 B live
image budget, and use the resident tray/launcher. z98res hosts the drop
listener and spawns no-arg `z98wall.exe --once`; z98drop is the foreground LAN
harness with its own `--qr`.

The P5-M4B kit adds the W9x PQ path: `z98tls` is the PQ TLS capability probe
(`version`, `group`, `cert_sig`, `fallback`; recorded fixtures under
`z98tls/tests/fixtures/`), and `tls_demo` is the HTTPS GET/POST demo with
explicit `--pq`/`--aes256` offers that prints `tls_group=`/`tls_fallback=`.
Both import KERNEL32 + WSOCK32 only and ship `ca_store.bin` for the smoke test.

The P5-M4C kit adds the publish and local-pairing apps:

- `z98arch` — Internet Archive image publish (`--set-key`, `--forget`)
- `z98sky` — Bluesky image post (`--set-app-password`, `--forget`)
- `z98up` — YouTube OAuth upload (`--youtube`, `--set-client`,
  `--paste-refresh-token`, `--forget`)
- `z98clip` — P11 clipboard handoff server, launched from the z98res
  `Share clipboard` menu (default off)
- `qrtool` — QR BMP export and capacity report
- P15 photo ingest — z98res polls `COLLECT\INBOX` every 5 s and spawns
  `z98wall.exe --ingest`; the image stage budget is **24,000,000 bytes
  (10M+8M+6M), not 8 MB**

Credentials are stored beside each executable through std_state CRC +
rollback, never in `wall.ini`/`resident.ini`, and crash backtraces are redacted.
`resident.ini.sample` includes `[menu.3]`-`[menu.5]` for the three publish CLIs
and `[menu.6]` Open collection, plus the existing wallpaper/QR/LAN entries.

Bilibili is **not supported**: no Bilibili, upos, `std_cookies`, WBI,
`bili_jct`, `SESSDATA`, `qrcode_key`, or `X-Upos-Auth` code or sample is
shipped.

Hardware OWC/MSVC/Win98, live archive.org/bsky.social/YouTube acceptance,
OAuth consent, live PQ endpoints, and real-hardware TLS results remain
operator evidence and are **PENDING**. Nothing here claims a hardware PASS.

Start with `cookbook.md`.
