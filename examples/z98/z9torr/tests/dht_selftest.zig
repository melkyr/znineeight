// dht_selftest.zig — z9torr standalone harness: in-process DHT self-test.
//
// Two in-process DHT nodes: B knows a peer for an info_hash; A sends get_peers
// to B over real loopback UDP and must learn that peer from B's response.
//
// Build (binding recipe):
//   mkdir -p out
//   timeout 120 /tmp/z9_m0_seed/zig1_5_clean -fsafe -o out tests/dht_selftest.zig
//   sh out/build_target.sh linux out/prog

const std = @import("std");
const std_net = @import("std_net");
const dht = @import("../dht.zig");
const tracker = @import("../tracker.zig");

var g_test_buf: [262144]u8;

fn fillId(id: *[20]u8, seed: u32) void {
    var st: u32 = seed;
    if (st == 0) st = 1;
    for (0..20) |i| {
        st = st *% @intCast(u32, 1664525) +% @intCast(u32, 1013904223);
        id[i] = @intCast(u8, (st >> 16) & @intCast(u32, 0xFF));
    }
}

fn parseU16(s: []const u8) ?u16 {
    if (s.len == 0) return null;
    var v: u64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        var c: u8 = s[i];
        if (c < '0' or c > '9') return null;
        v = v * 10 + @intCast(u64, c - '0');
        if (v > @intCast(u64, 65535)) return null;
    }
    return @intCast(u16, v);
}

fn envU16(name: []const u8, def: u16) u16 {
    if (std.os.env(name)) |sv| {
        if (parseU16(sv)) |v| return v;
    }
    return def;
}

fn ipBeToAddr(ip_be: u32) std_net.IpAddr {
    return std_net.IpAddr{
        .a = @intCast(u8, ip_be & @intCast(u32, 0xFF)),
        .b = @intCast(u8, (ip_be >> 8) & @intCast(u32, 0xFF)),
        .c = @intCast(u8, (ip_be >> 16) & @intCast(u32, 0xFF)),
        .d = @intCast(u8, (ip_be >> 24) & @intCast(u32, 0xFF)),
    };
}

fn fail(msg: []const u8) void {
    var p: []const u8 = "dht selftest: FAIL: ";
    std.io.write(p);
    std.io.write(msg);
    var nl: []const u8 = "\n";
    std.io.write(nl);
}

pub fn selfTest() i32 {
    if (std_net.init() != 0) {
        fail("net init");
        return 1;
    }
    var port_a: u16 = envU16("Z9TORR_DHT_PORT_A", 6977);
    var port_b: u16 = envU16("Z9TORR_DHT_PORT_B", 6978);
    var arena: std.arena.Arena = std.arena.init(g_test_buf[0..]);

    var id_a: [20]u8 = [20]u8{0};
    for (id_a) |*item| {
        item.* = 0;
    }
    var id_b: [20]u8 = [20]u8{0};
    for (id_b) |*item| {
        item.* = 0;
    }
    fillId(&id_a, 11);
    fillId(&id_b, 22);

    var da: dht.Dht = dht.zeroDht();
    var db: dht.Dht = dht.zeroDht();
    dht.dhtInit(&da, port_a, id_a) catch {
        fail("bind A");
        return 1;
    };
    dht.dhtInit(&db, port_b, id_b) catch {
        fail("bind B");
        return 1;
    };
    defer std_net.close(da.sock);
    defer std_net.close(db.sock);
    std_net.udpSetTimeout(&da.sock, 2000) catch {};
    std_net.udpSetTimeout(&db.sock, 2000) catch {};

    var ih: [20]u8 = [20]u8{0};
    for (ih) |*item| {
        item.* = 0;
    }
    fillId(&ih, 77);
    for (0..dht.NODE_ID_LEN) |k| {
        db.peer_ih[k] = ih[k];
    }
    db.has_peer_ih = true;

    var want: tracker.PeerAddr = tracker.PeerAddr{ .ip_be = @intCast(u32, 0x0100007F), .port = 6881 };
    if (!dht.dhtAddPeer(&db, want.ip_be, want.port)) {
        fail("register peer at B");
        return 1;
    }

    // 0. F1: every emitted KRPC dict must be canonically keyed (strictly
    //    ascending). Independently decode each builder's bytes and check.
    var c_tid: [4]u8 = [4]u8{ 'c', 'a', 'n', '0' };
    var cp: []u8 = dht.makePing(&arena, c_tid[0..], da.id[0..]);
    var cf: []u8 = dht.makeFindNode(&arena, c_tid[0..], da.id[0..], ih[0..]);
    var ca: []u8 = dht.makeAnnouncePeer(&arena, c_tid[0..], da.id[0..], ih[0..], 6881, "z9t0");
    if (!dht.canonicalDicts(&arena, cp) or !dht.canonicalDicts(&arena, cf) or !dht.canonicalDicts(&arena, ca)) {
        fail("a KRPC query builder emitted non-canonical keys");
        return 1;
    }

    // 1. A -> B: get_peers.
    var tid: [4]u8 = [4]u8{ 't', 'e', 's', 't' };
    var q: []u8 = dht.makeGetPeers(&arena, tid[0..], da.id[0..], ih[0..]);
    if (!dht.canonicalDicts(&arena, q)) {
        fail("get_peers query not canonical");
        return 1;
    }
    std_net.udpSendTo(&da.sock, ipBeToAddr(@intCast(u32, 0x0100007F)), port_b, q) catch {
        fail("send A->B");
        return 1;
    };

    var buf: [dht.RECV_MAX]u8 = [dht.RECV_MAX]u8{0};
    for (buf) |*item| {
        item.* = 0;
    }
    var fa: std_net.IpAddr = std_net.IpAddr{ .a = 0, .b = 0, .c = 0, .d = 0 };
    var fp: u16 = 0;
    const n = std_net.udpRecvFrom(&db.sock, buf[0..], &fa, &fp) catch {
        fail("recv at B");
        return 1;
    };
    if (n == 0) {
        fail("empty datagram at B");
        return 1;
    }

    // 2. B handles the query and replies to A.
    var g_empty: [1]u8 = [1]u8{0};
    var resp: []u8 = g_empty[0..0];
    if (!dht.handleDatagram(&arena, &db, buf[0..n], fa, fp, &resp)) {
        fail("B produced no get_peers response");
        return 1;
    }
    if (!dht.canonicalDicts(&arena, resp)) {
        fail("get_peers response not canonical");
        return 1;
    }
    std_net.udpSendTo(&db.sock, fa, fp, resp) catch {
        fail("send B->A");
        return 1;
    };

    // 3. A receives and parses; must learn the registered peer.
    var fa2: std_net.IpAddr = std_net.IpAddr{ .a = 0, .b = 0, .c = 0, .d = 0 };
    var fp2: u16 = 0;
    const n2 = std_net.udpRecvFrom(&da.sock, buf[0..], &fa2, &fp2) catch {
        fail("recv at A");
        return 1;
    };
    var got_raw = std.arena.alloc(&arena, dht.PEERS_MAX * @sizeOf(tracker.PeerAddr)) catch {
        fail("alloc result peers");
        return 1;
    };
    var got: []tracker.PeerAddr = @ptrCast([*]tracker.PeerAddr, got_raw)[0..dht.PEERS_MAX];
    // Pass the query's tid: the response must match it (BEP 5 transaction).
    const ng = dht.parseResponse(&arena, &da, buf[0..n2], tid[0..], got);
    if (ng < 1) {
        fail("A learned no peer from get_peers values (or tid mismatch)");
        return 1;
    }
    if (got[0].ip_be != want.ip_be or got[0].port != want.port) {
        fail("A learned a different peer");
        return 1;
    }

    std_net.cleanup();
    var ok: []const u8 = "dht selftest: PASS (get_peers two-node discovery)\n";
    std.io.write(ok);
    return 0;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    _ = argc;
    _ = argv;
    std.os.exit(selfTest());
}
