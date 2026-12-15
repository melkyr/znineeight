// pex_selftest.zig — z9torr standalone harness: in-process PEX self-test.
//
// A synthetic BEP 10 extended handshake negotiates `ut_pex`, a `ut_pex`
// message's `added` list names two peers that must reach the scheduler
// (addPeer); a re-send is deduped, a drop-only message is a no-op, an
// un-negotiated id is ignored, and every emitted dict is canonically keyed (F1).
//
// Build (binding recipe):
//   mkdir -p out
//   timeout 120 /tmp/z9_m0_seed/zig1_5_clean -fsafe -o out tests/pex_selftest.zig
//   sh out/build_target.sh linux out/prog

const std = @import("std");
const bencode = @import("std_bencode");
const pex = @import("../pex.zig");
const scheduler = @import("../scheduler.zig");
const torrent = @import("../torrent.zig");
const dht = @import("../dht.zig");

var g_test_buf: [2097152]u8;
var g_hashes: [120]u8;
var g_zero_alist: [8][]const u8;

fn bv(b: []const u8) bencode.Value {
    return bencode.Value{ .bytes = b };
}

fn bd(entries: []bencode.Entry) bencode.Value {
    return bencode.Value{ .dict = entries };
}

fn be(k: []const u8, v: bencode.Value) bencode.Entry {
    return bencode.Entry{ .key = k, .value = v };
}

fn fail(msg: []const u8) void {
    var p: []const u8 = "pex selftest: FAIL: ";
    std.io.write(p);
    std.io.write(msg);
    var nl: []const u8 = "\n";
    std.io.write(nl);
}

fn makeTorrent() torrent.Torrent {
    var ih: [20]u8 = [20]u8{0};
    for (ih) |*item| item.* = 0;
    for (g_hashes) |*item| item.* = 0;
    var alist: [8][]const u8 = g_zero_alist;
    var e: []const u8 = "";
    for (alist) |*item| item.* = e;
    return torrent.Torrent{
        .announce = e,
        .announce_list = alist,
        .announce_count = 0,
        .info_hash = ih,
        .name = "pex",
        .piece_length = 1024,
        .piece_hashes = g_hashes[0..],
        .total_length = 6144,
    };
}

// Build a `[extended_id, body...]` buffer in `dst`, returning the used length.
fn extMessage(dst: []u8, ext_id: u8, body: []const u8) usize {
    dst[0] = ext_id;
    var i: usize = 0;
    while (i < body.len) : (i += 1) {
        dst[1 + i] = body[i];
    }
    return 1 + body.len;
}

pub fn selfTest() i32 {
    var arena: std.arena.Arena = std.arena.init(g_test_buf[0..]);
    var t: torrent.Torrent = makeTorrent();
    var s: scheduler.Scheduler = scheduler.schedulerInit(&arena, t, 8) catch {
        fail("schedulerInit");
        return 1;
    };
    var p: pex.PexState = pex.PexState{ .ut_pex_id = 0, .negotiated = false };
    pex.pexInit(&p);

    // 0. F1: emitted extended dicts must be canonically keyed. Decode each
    //    builder's bytes independently and verify strictly-ascending keys.
    var hsbuilt: []u8 = pex.pexBuildHandshake(&arena, 6881);
    var upbuilt: []u8 = pex.pexBuildUtPex(&arena, "127.0.0.1:6881");
    if (!dht.canonicalDicts(&arena, hsbuilt) or !dht.canonicalDicts(&arena, upbuilt)) {
        fail("emitted PEX dict not canonical");
        return 1;
    }

    // 1. BEP 10 handshake negotiates ut_pex = 3 and adds no peers.
    var hs_body: []const u8 = "d1:md6:ut_pexi3ee1:v6:z9torre";
    var msgbuf: [256]u8 = [256]u8{0};
    for (msgbuf) |*item| {
        item.* = 0;
    }
    var hs_len: usize = extMessage(msgbuf[0..], pex.EXT_HANDSHAKE_ID, hs_body);
    var added0: u32 = pex.pexOnExtended(&arena, &p, &s, msgbuf[0..hs_len]);
    if (added0 != 0) {
        fail("handshake added peers");
        return 1;
    }
    if (!p.negotiated or p.ut_pex_id != 3) {
        fail("ut_pex id not negotiated");
        return 1;
    }
    if (s.active_peer_count != 0) {
        fail("handshake should leave the scheduler empty");
        return 1;
    }

    // 2. A ut_pex message with two `added` peers must add both.
    var added: [12]u8 = [12]u8{0};
    for (added) |*item| {
        item.* = 0;
    }
    added[0] = 127;
    added[1] = 0;
    added[2] = 0;
    added[3] = 1;
    added[4] = @intCast(u8, 0x15);
    added[5] = @intCast(u8, 0xB3); // 127.0.0.1:5555
    added[6] = 10;
    added[7] = 0;
    added[8] = 0;
    added[9] = 1;
    added[10] = @intCast(u8, 0x1A);
    added[11] = @intCast(u8, 0x0A); // 10.0.0.1:6666
    var flags: [2]u8 = [2]u8{ 0, 0 };
    var entries: [3]bencode.Entry = [3]bencode.Entry{
        be("added", bv(added[0..12])),
        be("added.f", bv(flags[0..2])),
        be("dropped", bv("")),
    };
    var root: bencode.Value = bd(entries[0..3]);
    var body: []u8 = bencode.encode(&arena, root) catch {
        fail("encode ut_pex");
        return 1;
    };
    if (body.len + 1 > msgbuf.len) {
        fail("ut_pex too large for scratch");
        return 1;
    }
    if (!dht.canonicalDicts(&arena, body)) {
        fail("ut_pex added/added.f/dropped not canonical");
        return 1;
    }
    var up_len: usize = extMessage(msgbuf[0..], p.ut_pex_id, body);
    var added1: u32 = pex.pexOnExtended(&arena, &p, &s, msgbuf[0..up_len]);
    if (added1 != 2) {
        fail("ut_pex did not add two peers");
        return 1;
    }
    if (s.active_peer_count != 2) {
        fail("scheduler active count != 2");
        return 1;
    }

    // 3. Re-sending the same message is deduped: zero new peers.
    var added2: u32 = pex.pexOnExtended(&arena, &p, &s, msgbuf[0..up_len]);
    if (added2 != 0 or s.active_peer_count != 2) {
        fail("duplicate ut_pex not deduped");
        return 1;
    }

    // 4. A drop-only ut_pex adds nothing and keeps the two peers (no-op drops).
    var dentries: [1]bencode.Entry = [1]bencode.Entry{
        be("dropped", bv(added[0..12])),
    };
    var droot: bencode.Value = bd(dentries[0..1]);
    var dbody: []u8 = bencode.encode(&arena, droot) catch {
        fail("encode drop-only ut_pex");
        return 1;
    };
    var dlen: usize = extMessage(msgbuf[0..], p.ut_pex_id, dbody);
    var added3: u32 = pex.pexOnExtended(&arena, &p, &s, msgbuf[0..dlen]);
    if (added3 != 0 or s.active_peer_count != 2) {
        fail("drop-only ut_pex changed the scheduler");
        return 1;
    }

    // 5. An un-negotiated extension id is ignored.
    var added4: u32 = pex.pexOnExtended(&arena, &p, &s, msgbuf[0..up_len]);
    msgbuf[0] = 9;
    added4 = pex.pexOnExtended(&arena, &p, &s, msgbuf[0..up_len]);
    if (added4 != 0 or s.active_peer_count != 2) {
        fail("unknown extension id changed the scheduler");
        return 1;
    }

    var ok: []const u8 = "pex selftest: PASS (handshake + ut_pex added/dropped feed addPeer)\n";
    std.io.write(ok);
    return 0;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    _ = argc;
    _ = argv;
    std.os.exit(selfTest());
}
