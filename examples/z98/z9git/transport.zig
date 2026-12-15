// transport.zig -- z9git composite per-URL HTTP(S) transport dispatcher.

const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const os = @import("std_os.zig");
const http = @import("std_http.zig");
const x509 = @import("std_x509.zig");
const plain_http = @import("../common/plain_http.zig");
const tls_http = @import("../common/tls_http.zig");

pub const TransportFactory = http.TransportFactory;

pub const TransportState = struct {
    arena: *arena_mod.Arena,
    plain: plain_http.PlainState,
    real: tls_http.RealFactory,
};

pub const CompositeState = TransportState;

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn dirname(path: []const u8) []const u8 {
    var cut = path.len;
    while (cut > 0) {
        if (path[cut - 1] == '/' or path[cut - 1] == '\\') break;
        cut -= 1;
    }
    if (cut == 0) return "";
    return path[0 .. cut - 1];
}

fn joinPath(arena: *arena_mod.Arena, a: []const u8, b: []const u8) ![]u8 {
    const n = a.len + b.len;
    const raw = arena_mod.alloc(arena, n) catch return error.OutOfMemory;
    var i: usize = 0;
    while (i < a.len) : (i += 1) raw[i] = a[i];
    i = 0;
    while (i < b.len) : (i += 1) raw[a.len + i] = b[i];
    return raw[0..n];
}

fn loadDefaultStore(arena: *arena_mod.Arena, store: *x509.TrustStore) error{ Transport, OutOfMemory }!void {
    var path: []const u8 = "ca_store.bin";
    if (!file_mod.exists(path)) {
        const argv0 = os.argv(0);
        const dir = dirname(argv0);
        if (dir.len > 0) {
            const alt = joinPath(arena, dir, "/ca_store.bin") catch return error.OutOfMemory;
            if (file_mod.exists(alt)) {
                path = alt;
            } else {
                path = "examples/z98/demo/tls_demo/ca_store.bin";
            }
        } else {
            path = "examples/z98/demo/tls_demo/ca_store.bin";
        }
    }
    const raw = file_mod.readAll(arena, path) catch return error.Transport;
    x509.trustStoreLoad(arena, raw, store) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Transport;
    };
}

fn openComposite(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const st: *TransportState = @ptrCast(*TransportState, state);
    if (startsWith(url, "http://")) {
        const pf = plain_http.factory(&st.plain);
        return pf.open_fn(pf.state, url);
    }
    if (startsWith(url, "https://")) {
        if (!st.real.store_loaded) {
            loadDefaultStore(st.arena, &st.real.store) catch |e| {
                if (e == error.OutOfMemory) return error.OutOfMemory;
                return error.ConnectFailed;
            };
            st.real.store_loaded = true;
        }
        return st.real.factory.open_fn(st.real.factory.state, url);
    }
    return error.ConnectFailed;
}

pub fn init(state: *TransportState, arena: *arena_mod.Arena, timeout_ms: u32) void {
    state.arena = arena;
    plain_http.init(&state.plain, arena, timeout_ms);
    tls_http.realFactoryInit(&state.real, arena);
}

pub fn factory(state: *TransportState) http.TransportFactory {
    return http.TransportFactory{
        .state = @ptrCast(*void, state),
        .open_fn = openComposite,
    };
}
