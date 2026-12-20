> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

Provenance: locally authored (no external suite copied). Expected stdout: `ws frames ok`, exit code 0.

std_ws frame codec: RFC 6455 masking example, encodeClientFrame lengths 0/1/125/126/127, OutputTooSmall/filled, fresh caller mask, align-safe maskPayload offsets 0..3, split-offset frame parsing for client/server sides, RSV/invalid opcode, lengths, mask requirement, control limits/interleave, ping/pong, close helpers/parser codes/UTF8/truncation, terminal close ignores trailing bytes in the same chunk, @sizeOf(WsParser)<=64 KiB.
