// checkout.zig -- z9git tree parsing, preflight, materialize, remove and checkout.

const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const objects = @import("objects.zig");
const pack_mod = @import("pack.zig");
const repo = @import("repo.zig");

const ObjectId = repo.ObjectId;
const GitError = repo.GitError;

pub const BlobFetcher = repo.BlobFetcher;

const PATH_BUF: usize = 4096;
const INDEX_ENTRY_BYTES: usize = 20;
const MAX_DEPTH: usize = 64;
const MODE_DIR: u32 = 16384; // 040000
const MODE_LINK: u32 = 40960; // 0120000
const MODE_GITLINK: u32 = 57344; // 160000
const CHECKOUT_SCRATCH_MAX: usize = 8 * 1024 * 1024;

pub const TreeEntry = struct {
    mode: u32,
    name: []const u8,
    id: ObjectId,
    is_dir: bool,
};

pub fn parseTree(arena: *arena_mod.Arena, data: []const u8) GitError![]TreeEntry {
    var count: usize = 0;
    var p: usize = 0;
    while (p < data.len) {
        const sp = repo.findByte(data, p, ' ');
        if (sp < 0) return error.Protocol;
        const nul = repo.findByte(data, @intCast(usize, sp) + 1, 0);
        if (nul < 0) return error.Protocol;
        const next = @intCast(usize, nul) + 1 + INDEX_ENTRY_BYTES;
        if (next > data.len) return error.Protocol;
        count += 1;
        p = next;
    }
    const raw = arena_mod.alloc(arena, count * @sizeOf(TreeEntry)) catch return error.OutOfMemory;
    const entries = @ptrCast([*]TreeEntry, raw)[0..count];
    p = 0;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const sp = repo.findByte(data, p, ' ');
        if (sp < 0) return error.Protocol;
        const nul = repo.findByte(data, @intCast(usize, sp) + 1, 0);
        if (nul < 0) return error.Protocol;
        var mode: u32 = 0;
        var k: usize = p;
        while (k < @intCast(usize, sp)) : (k += 1) {
            const c = data[k];
            if (c < '0' or c > '7') return error.Protocol;
            mode = mode * 8 + @intCast(u32, c - '0');
        }
        var id: ObjectId = undefined;
        var j: usize = 0;
        while (j < 20) : (j += 1) id[j] = data[@intCast(usize, nul) + 1 + j];
        entries[i] = TreeEntry{
            .mode = mode,
            .name = data[@intCast(usize, sp) + 1 .. @intCast(usize, nul)],
            .id = id,
            .is_dir = mode == MODE_DIR,
        };
        p = @intCast(usize, nul) + 1 + INDEX_ENTRY_BYTES;
    }
    return entries;
}

fn goodName(name: []const u8) bool {
    if (name.len == 0) return false;
    if (repo.eq(name, ".") or repo.eq(name, "..")) return false;
    var i: usize = 0;
    while (i < name.len) : (i += 1) {
        if (name[i] == '/' or name[i] == '\\') return false;
    }
    return true;
}

fn findEntry(entries: []TreeEntry, name: []const u8) ?usize {
    var i: usize = 0;
    while (i < entries.len) : (i += 1) {
        if (repo.eq(entries[i].name, name)) return i;
    }
    return null;
}

fn preflightTree(arena: *arena_mod.Arena, scratch: *arena_mod.Arena, store: *objects.Store, has_old: bool, old_tree: ObjectId, new_tree: ObjectId, base: []const u8, depth: usize) GitError!void {
    if (depth > MAX_DEPTH) return error.Protocol;
    arena_mod.reset(scratch);
    var new_obj: objects.TypedObject = undefined;
    try repo.readTyped(scratch, store, new_tree, &new_obj);
    if (new_obj.ty != objects.ObjType.tree) {
        objects.freeTyped(&new_obj);
        return error.Protocol;
    }
    const new_entries = parseTreeCopy(arena, new_obj.data) catch |e| {
        objects.freeTyped(&new_obj);
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Protocol;
    };
    objects.freeTyped(&new_obj);
    var old_entries: []TreeEntry = undefined;
    if (has_old) {
        arena_mod.reset(scratch);
        var old_obj: objects.TypedObject = undefined;
        try repo.readTyped(scratch, store, old_tree, &old_obj);
        if (old_obj.ty != objects.ObjType.tree) {
            objects.freeTyped(&old_obj);
            return error.Protocol;
        }
        old_entries = parseTreeCopy(arena, old_obj.data) catch |e| {
            objects.freeTyped(&old_obj);
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return error.Protocol;
        };
        objects.freeTyped(&old_obj);
    }
    arena_mod.reset(scratch);
    var i: usize = 0;
    while (i < new_entries.len) : (i += 1) {
        const new = new_entries[i];
        if (!goodName(new.name)) return error.Protocol;
        const path = try repo.join3(arena, base, "/", new.name);
        var old_index: ?usize = null;
        if (has_old) old_index = findEntry(old_entries, new.name);
        if (old_index) |oi| {
            const old = old_entries[oi];
            const old_is_dir = old.is_dir or old.mode == MODE_GITLINK;
            const new_is_dir = new.is_dir or new.mode == MODE_GITLINK;
            if (old_is_dir and new_is_dir) {
                if (new.mode == MODE_GITLINK) {
                } else if (old.mode == MODE_GITLINK) {
                    try preflightTree(arena, scratch, store, false, new.id, new.id, path, depth + 1);
                } else {
                    try preflightTree(arena, scratch, store, true, old.id, new.id, path, depth + 1);
                }
            } else if (old_is_dir and !new_is_dir) {
                if (old.mode == MODE_GITLINK) {
                } else {
                    return error.UnsupportedTransition;
                }
            } else if (!old_is_dir and new_is_dir) {
                if (new.mode == MODE_GITLINK) {
                } else {
                    try preflightTree(arena, scratch, store, false, new.id, new.id, path, depth + 1);
                }
            }
        } else {
            if (file_mod.exists(path)) return error.UntrackedCollision;
            if (new.is_dir) {
                try preflightTree(arena, scratch, store, false, new.id, new.id, path, depth + 1);
            }
        }
    }
}

fn parseTreeCopy(arena: *arena_mod.Arena, data: []const u8) GitError![]TreeEntry {
    var count: usize = 0;
    var p: usize = 0;
    while (p < data.len) {
        const sp = repo.findByte(data, p, ' ');
        if (sp < 0) return error.Protocol;
        const nul = repo.findByte(data, @intCast(usize, sp) + 1, 0);
        if (nul < 0) return error.Protocol;
        const next = @intCast(usize, nul) + 1 + INDEX_ENTRY_BYTES;
        if (next > data.len) return error.Protocol;
        count += 1;
        p = next;
    }
    const raw = arena_mod.alloc(arena, count * @sizeOf(TreeEntry)) catch return error.OutOfMemory;
    const entries = @ptrCast([*]TreeEntry, raw)[0..count];
    p = 0;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const sp = repo.findByte(data, p, ' ');
        if (sp < 0) return error.Protocol;
        const nul = repo.findByte(data, @intCast(usize, sp) + 1, 0);
        if (nul < 0) return error.Protocol;
        var mode: u32 = 0;
        var k: usize = p;
        while (k < @intCast(usize, sp)) : (k += 1) {
            const c = data[k];
            if (c < '0' or c > '7') return error.Protocol;
            mode = mode * 8 + @intCast(u32, c - '0');
        }
        var id: ObjectId = undefined;
        var j: usize = 0;
        while (j < 20) : (j += 1) id[j] = data[@intCast(usize, nul) + 1 + j];
        const name_src = data[@intCast(usize, sp) + 1 .. @intCast(usize, nul)];
        const name_raw = arena_mod.alloc(arena, name_src.len) catch return error.OutOfMemory;
        j = 0;
        while (j < name_src.len) : (j += 1) name_raw[j] = name_src[j];
        entries[i] = TreeEntry{
            .mode = mode,
            .name = name_raw[0..name_src.len],
            .id = id,
            .is_dir = mode == MODE_DIR,
        };
        p = @intCast(usize, nul) + 1 + INDEX_ENTRY_BYTES;
    }
    return entries;
}

fn writeLink(path: []const u8, target: []const u8) GitError!void {
    file_mod.remove(path) catch {};
    if (@isWindows()) {
        file_mod.writeAll(path, target) catch return error.Io;
        return;
    }
    var pbuf: [PATH_BUF]u8 = undefined;
    var tbuf: [PATH_BUF]u8 = undefined;
    if (!repo.cstr(path, pbuf[0..])) return error.Io;
    if (!repo.cstr(target, tbuf[0..])) return error.Io;
    if (repo.symlink(@ptrCast([*]const u8, &tbuf[0]), @ptrCast([*]const u8, &pbuf[0])) != 0) {
        return error.Io;
    }
}

pub fn checkoutScratchAlloc(arena: *arena_mod.Arena) ?[]u8 {
    var n = arena.capacity / 2;
    if (n > CHECKOUT_SCRATCH_MAX) n = CHECKOUT_SCRATCH_MAX;
    if (n < 64 * 1024) n = 64 * 1024;
    return pack_mod.dynAlloc(n);
}

const FileSinkState = struct {
    f: file_mod.File,
};

fn fileSinkWrite(state: *void, data: []const u8) !void {
    const s = @ptrCast(*FileSinkState, state);
    var off: usize = 0;
    while (off < data.len) {
        const n = file_mod.write(&s.f, data[off..]) catch return error.Io;
        if (n == 0) return error.Io;
        off += n;
    }
}

fn writeObjectToFile(scratch: *arena_mod.Arena, store: *objects.Store, id: ObjectId, path: []const u8) GitError!void {
    file_mod.remove(path) catch {};
    const f = file_mod.open(scratch, path, file_mod.Mode.Write) catch return error.Io;
    var st = FileSinkState{ .f = f };
    var sink = objects.ObjectSink{ .state = @ptrCast(*void, &st), .write_fn = fileSinkWrite };
    objects.storeReadTo(scratch, store, id, &sink) catch |e| {
        file_mod.close(&st.f);
        if (e == error.OutOfMemory) return error.OutOfMemory;
        if (e == error.Io) return error.Io;
        return error.ObjectStore;
    };
    file_mod.flush(&st.f) catch {
        file_mod.close(&st.f);
        return error.Io;
    };
    file_mod.close(&st.f);
}

fn fetchMissingInTree(arena: *arena_mod.Arena, scratch: *arena_mod.Arena, store: *objects.Store, entries: []TreeEntry, fetcher: ?*BlobFetcher) GitError!void {
    _ = arena;
    const f = fetcher orelse return;
    if (entries.len == 0) return;
    const raw_buf = pack_mod.dynAlloc(entries.len * 20) orelse return error.OutOfMemory;
    defer pack_mod.dynFree(raw_buf);
    const raw = raw_buf[0 .. entries.len * 20];

    var count: usize = 0;
    var i: usize = 0;
    while (i < entries.len) : (i += 1) {
        if (entries[i].is_dir or entries[i].mode == MODE_GITLINK) continue;
        arena_mod.reset(scratch);
        if (repo.storeHas(scratch, store, entries[i].id)) continue;
        repo.idToBytes(raw, count * 20, entries[i].id);
        count += 1;
    }
    if (count == 0) return;
    try f.fetch_fn(f.state, raw[0 .. count * 20], count);
}

fn prefetchTreeBlobs(arena: *arena_mod.Arena, scratch: *arena_mod.Arena, store: *objects.Store, tree_id: ObjectId, fetcher: *BlobFetcher, depth: usize) GitError!void {
    if (depth > MAX_DEPTH) return error.Protocol;
    arena_mod.reset(scratch);
    var obj: objects.TypedObject = undefined;
    try repo.readTyped(scratch, store, tree_id, &obj);
    if (obj.ty != objects.ObjType.tree) {
        objects.freeTyped(&obj);
        return error.Protocol;
    }
    var tmp_bytes = obj.data.len * 4 + 8192;
    if (tmp_bytes < 65536) tmp_bytes = 65536;
    if (tmp_bytes > 64 * 1024 * 1024) tmp_bytes = 64 * 1024 * 1024;
    const tmp_raw = pack_mod.dynAlloc(tmp_bytes) orelse {
        objects.freeTyped(&obj);
        return error.OutOfMemory;
    };
    var tmp = arena_mod.init(tmp_raw[0..tmp_bytes]);
    const entries = parseTreeCopy(&tmp, obj.data) catch |e| {
        objects.freeTyped(&obj);
        pack_mod.dynFree(tmp_raw);
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Protocol;
    };
    objects.freeTyped(&obj);
    arena_mod.reset(scratch);
    try fetchMissingInTree(arena, scratch, store, entries, fetcher);
    const child_raw = pack_mod.dynAlloc(entries.len * 20 + 1) orelse {
        pack_mod.dynFree(tmp_raw);
        return error.OutOfMemory;
    };
    defer pack_mod.dynFree(child_raw);
    var child_count: usize = 0;
    var i: usize = 0;
    while (i < entries.len) : (i += 1) {
        if (entries[i].is_dir) {
            repo.idToBytes(child_raw, child_count * 20, entries[i].id);
            child_count += 1;
        }
    }
    pack_mod.dynFree(tmp_raw);
    i = 0;
    while (i < child_count) : (i += 1) {
        var cid: ObjectId = undefined;
        repo.idFromBytes(child_raw, i * 20, &cid);
        try prefetchTreeBlobs(arena, scratch, store, cid, fetcher, depth + 1);
    }
}

fn materializeTreeWith(arena: *arena_mod.Arena, scratch: *arena_mod.Arena, store: *objects.Store, tree_id: ObjectId, base: []const u8, depth: usize, fetcher: ?*BlobFetcher) GitError!void {
    if (depth > MAX_DEPTH) return error.Protocol;
    arena_mod.reset(scratch);
    var obj: objects.TypedObject = undefined;
    try repo.readTyped(scratch, store, tree_id, &obj);
    defer objects.freeTyped(&obj);
    if (obj.ty != objects.ObjType.tree) return error.Protocol;
    const entries = try parseTreeCopy(arena, obj.data);
    arena_mod.reset(scratch);
    try fetchMissingInTree(arena, scratch, store, entries, fetcher);
    try repo.mkdirPath(base);

    var i: usize = 0;
    while (i < entries.len) : (i += 1) {
        const e = entries[i];
        if (!goodName(e.name)) return error.Protocol;
        const path = try repo.join3(arena, base, "/", e.name);
        if (e.is_dir) {
            try materializeTreeWith(arena, scratch, store, e.id, path, depth + 1, fetcher);
        } else if (e.mode == MODE_GITLINK) {
            if (!repo.dirExists(arena, path)) {
                file_mod.remove(path) catch {};
            }
            try repo.mkdirPath(path);
        } else if (e.mode == MODE_LINK) {
            arena_mod.reset(scratch);
            var blob: objects.TypedObject = undefined;
            try repo.readTyped(scratch, store, e.id, &blob);
            defer objects.freeTyped(&blob);
            if (blob.ty != objects.ObjType.blob) return error.Protocol;
            try writeLink(path, blob.data);
            arena_mod.reset(scratch);
        } else {
            arena_mod.reset(scratch);
            try writeObjectToFile(scratch, store, e.id, path);
            arena_mod.reset(scratch);
        }
    }
}

pub fn materializeTree(arena: *arena_mod.Arena, scratch: *arena_mod.Arena, store: *objects.Store, tree_id: ObjectId, base: []const u8, depth: usize) GitError!void {
    try materializeTreeWith(arena, scratch, store, tree_id, base, depth, null);
}

fn removeTrackedFile(path: []const u8) GitError!void {
    file_mod.remove(path) catch {
        if (file_mod.exists(path)) return error.Io;
    };
}

fn removeTreePath(arena: *arena_mod.Arena, scratch: *arena_mod.Arena, store: *objects.Store, id: ObjectId, is_dir: bool, path: []const u8, depth: usize) GitError!void {
    if (depth > MAX_DEPTH) return error.Protocol;
    if (!is_dir) {
        try removeTrackedFile(path);
        return;
    }
    arena_mod.reset(scratch);
    var obj: objects.TypedObject = undefined;
    try repo.readTyped(scratch, store, id, &obj);
    if (obj.ty != objects.ObjType.tree) {
        objects.freeTyped(&obj);
        return error.Protocol;
    }
    const entries = parseTreeCopy(arena, obj.data) catch |e| {
        objects.freeTyped(&obj);
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Protocol;
    };
    objects.freeTyped(&obj);
    arena_mod.reset(scratch);
    var i: usize = 0;
    while (i < entries.len) : (i += 1) {
        const e = entries[i];
        if (!goodName(e.name)) return error.Protocol;
        const p = try repo.join3(arena, path, "/", e.name);
        if (e.mode == MODE_GITLINK) {
            repo.removeDirIfEmpty(p);
        } else {
            try removeTreePath(arena, scratch, store, e.id, e.is_dir, p, depth + 1);
        }
    }
    repo.removeDirIfEmpty(path);
}

fn removeAbsent(arena: *arena_mod.Arena, scratch: *arena_mod.Arena, store: *objects.Store, old_tree: ObjectId, new_tree: ObjectId, base: []const u8, depth: usize) GitError!void {
    if (depth > MAX_DEPTH) return error.Protocol;
    if (repo.idEql(old_tree, new_tree)) return;
    arena_mod.reset(scratch);
    var old_obj: objects.TypedObject = undefined;
    try repo.readTyped(scratch, store, old_tree, &old_obj);
    if (old_obj.ty != objects.ObjType.tree) {
        objects.freeTyped(&old_obj);
        return error.Protocol;
    }
    const old_entries = parseTreeCopy(arena, old_obj.data) catch |e| {
        objects.freeTyped(&old_obj);
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Protocol;
    };
    objects.freeTyped(&old_obj);
    arena_mod.reset(scratch);
    var new_obj: objects.TypedObject = undefined;
    try repo.readTyped(scratch, store, new_tree, &new_obj);
    if (new_obj.ty != objects.ObjType.tree) {
        objects.freeTyped(&new_obj);
        return error.Protocol;
    }
    const new_entries = parseTreeCopy(arena, new_obj.data) catch |e| {
        objects.freeTyped(&new_obj);
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Protocol;
    };
    objects.freeTyped(&new_obj);
    arena_mod.reset(scratch);
    var i: usize = 0;
    while (i < old_entries.len) : (i += 1) {
        const old = old_entries[i];
        if (!goodName(old.name)) return error.Protocol;
        const path = try repo.join3(arena, base, "/", old.name);
        if (findEntry(new_entries, old.name)) |ni| {
            const new = new_entries[ni];
            const old_is_dir = old.is_dir or old.mode == MODE_GITLINK;
            const new_is_dir = new.is_dir or new.mode == MODE_GITLINK;
            if (old_is_dir and new_is_dir) {
                if (new.mode == MODE_GITLINK) {
                    if (old.mode != MODE_GITLINK) {
                        try removeTreePath(arena, scratch, store, old.id, old.is_dir, path, depth + 1);
                    }
                    repo.removeDirIfEmpty(path);
                    try repo.mkdirPath(path);
                } else if (old.mode == MODE_GITLINK) {
                    repo.removeDirIfEmpty(path);
                } else {
                    try removeAbsent(arena, scratch, store, old.id, new.id, path, depth + 1);
                }
            } else if (old_is_dir and !new_is_dir) {
                if (old.mode == MODE_GITLINK) {
                    repo.removeDirIfEmpty(path);
                } else {
                    return error.UnsupportedTransition;
                }
            } else if (!old_is_dir and new_is_dir) {
                try removeTrackedFile(path);
            }
        } else {
            if (old.mode == MODE_GITLINK) {
                repo.removeDirIfEmpty(path);
            } else {
                try removeTreePath(arena, scratch, store, old.id, old.is_dir, path, depth + 1);
            }
        }
    }
}

fn worktreeRoot(arena: *arena_mod.Arena, git_dir: []const u8) GitError![]u8 {
    if (repo.eq(git_dir, ".git")) return ".";
    if (repo.endsWith(git_dir, "/.git")) {
        const raw = arena_mod.alloc(arena, git_dir.len - 5) catch return error.OutOfMemory;
        var i: usize = 0;
        while (i < git_dir.len - 5) : (i += 1) raw[i] = git_dir[i];
        if (git_dir.len - 5 == 0) return ".";
        return raw[0 .. git_dir.len - 5];
    }
    return ".";
}

fn updateHead(arena: *arena_mod.Arena, git_dir: []const u8, r: repo.Resolved, commit: ObjectId) GitError!void {
    const path = try repo.join2(arena, git_dir, "/HEAD");
    if (repo.startsWith(r.ref_name, "refs/heads/")) {
        const content = try repo.join3(arena, "ref: ", r.ref_name, "\n");
        file_mod.writeAll(path, content) catch return error.Io;
    } else {
        var buf: [41]u8 = undefined;
        repo.hexId(commit, buf[0..40]);
        buf[40] = '\n';
        file_mod.writeAll(path, buf[0..41]) catch return error.Io;
    }
}

pub fn checkoutHeadWith(arena: *arena_mod.Arena, dest_dir: []const u8, fetcher: ?*BlobFetcher) GitError!void {
    const dest_git = try repo.join2(arena, dest_dir, "/.git");
    const pack_dir = try repo.join2(arena, dest_git, "/objects/pack");
    var pack_bytes: u64 = 0;
    var pack_count: u64 = 0;
    repo.packDirStats(arena, pack_dir, &pack_bytes, &pack_count);
    if (pack_bytes > 0) {
        try repo.diskPreflightEstimate(dest_git, pack_bytes, pack_count);
    }
    var store: objects.Store = undefined;
    try repo.openStore(arena, dest_git, &store);
    defer objects.storeClose(&store);

    var head: repo.Resolved = undefined;
    if (!(try repo.resolveHead(arena, dest_git, &head))) return error.ObjectStore;
    var commit: ObjectId = undefined;
    try repo.peelToCommit(arena, &store, head.id, &commit);
    var tree: ObjectId = undefined;
    try repo.commitTree(arena, &store, commit, &tree);
    const scratch_raw = checkoutScratchAlloc(arena) orelse return error.OutOfMemory;
    defer pack_mod.dynFree(scratch_raw);
    var scratch = arena_mod.init(scratch_raw[0..scratch_raw.len]);
    if (fetcher) |f| {
        try prefetchTreeBlobs(arena, &scratch, &store, tree, f, 0);
        const gd = store.git_dir;
        objects.storeClose(&store);
        try repo.openStore(arena, gd, &store);
    }
    try materializeTreeWith(arena, &scratch, &store, tree, dest_dir, 0, null);
}

pub fn checkoutHead(arena: *arena_mod.Arena, dest_dir: []const u8) GitError!void {
    try checkoutHeadWith(arena, dest_dir, null);
}

pub fn checkoutRefWith(arena: *arena_mod.Arena, git_dir: []const u8, ref_name: []const u8, fetcher: ?*BlobFetcher) GitError!void {
    var store: objects.Store = undefined;
    try repo.openStore(arena, git_dir, &store);
    defer objects.storeClose(&store);

    var old_head: repo.Resolved = undefined;
    if (!(try repo.resolveHead(arena, git_dir, &old_head))) return error.ObjectStore;
    var old_commit: ObjectId = undefined;
    try repo.peelToCommit(arena, &store, old_head.id, &old_commit);
    var old_tree: ObjectId = undefined;
    try repo.commitTree(arena, &store, old_commit, &old_tree);

    const target = try repo.resolveUserRef(arena, git_dir, ref_name);
    var target_commit: ObjectId = undefined;
    try repo.peelToCommit(arena, &store, target.id, &target_commit);
    var target_tree: ObjectId = undefined;
    try repo.commitTree(arena, &store, target_commit, &target_tree);
    const root = try worktreeRoot(arena, git_dir);

    const scratch_raw = checkoutScratchAlloc(arena) orelse return error.OutOfMemory;
    defer pack_mod.dynFree(scratch_raw);
    var scratch = arena_mod.init(scratch_raw[0..scratch_raw.len]);
    try preflightTree(arena, &scratch, &store, true, old_tree, target_tree, root, 0);
    try removeAbsent(arena, &scratch, &store, old_tree, target_tree, root, 0);
    if (fetcher) |f| {
        try prefetchTreeBlobs(arena, &scratch, &store, target_tree, f, 0);
        const gd = store.git_dir;
        objects.storeClose(&store);
        try repo.openStore(arena, gd, &store);
    }
    try materializeTreeWith(arena, &scratch, &store, target_tree, root, 0, null);
    try updateHead(arena, git_dir, target, target_commit);
}

pub fn checkoutRef(arena: *arena_mod.Arena, git_dir: []const u8, ref_name: []const u8) GitError!void {
    try checkoutRefWith(arena, git_dir, ref_name, null);
}
