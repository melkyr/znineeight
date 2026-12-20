> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

Provenance: locally authored (no external suite copied). Expected stdout: `ws handshake ok`, exit code 0.

std_ws handshake 24-byte base64 key -> 28-byte accept; deterministic buildRequest header block; atomic OutputTooSmall leaves caller key_out unchanged; std_http incremental 101 header parser split at every offset + bytewise + leftover carry; wrong accept.
