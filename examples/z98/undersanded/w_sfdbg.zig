const os = @import("std_os.zig");
const io = @import("std_io.zig");
const file_mod = @import("std_file.zig");
const arena_mod = @import("std_arena.zig");

const DBG_CONTINUE: u32 = 0x00010002;
const EXCEPTION_DEBUG_EVENT: u32 = 1;
const CREATE_THREAD_DEBUG_EVENT: u32 = 2;
const CREATE_PROCESS_DEBUG_EVENT: u32 = 3;
const EXIT_THREAD_DEBUG_EVENT: u32 = 4;
const EXIT_PROCESS_DEBUG_EVENT: u32 = 5;
const LOAD_DLL_DEBUG_EVENT: u32 = 6;
const UNLOAD_DLL_DEBUG_EVENT: u32 = 7;
const OUTPUT_DEBUG_STRING_EVENT: u32 = 8;
const RIP_EVENT: u32 = 9;
const EXCEPTION_BREAKPOINT: u32 = 0x80000003;
const EXCEPTION_SINGLE_STEP: u32 = 0x80000004;
const CONTEXT_FULL: u32 = 0x00010007;

const CTX_EFLAGS: usize = 192;
const CTX_ESP: usize = 196;
const CTX_EDI: usize = 156;
const CTX_ESI: usize = 160;
const CTX_EBX: usize = 164;
const CTX_EDX: usize = 168;
const CTX_ECX: usize = 172;
const CTX_EAX: usize = 176;
const CTX_EBP: usize = 180;
const CTX_EIP: usize = 184;

const MAX_DLLS: usize = 128;
const STACK_WORDS_MAX: usize = 8;
const BT_FRAMES_MAX: usize = 8;
const LINE_MAX: usize = 512;
const TARGET_MAX: usize = 1024;
const CMD_MAX: usize = 8192;

const Dll = struct {
    base: u32,
    active: bool,
};

const State = struct {
    log: file_mod.File,
    process: *void,
    thread: *void,
    pid: u32,
    tid: u32,
    process_base: u32,
    skip_loader_bp: bool,
    dlls: [MAX_DLLS]Dll,
    dll_n: usize,
};

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn nullConst() *const void {
    return @ptrCast(*const void, @intToPtr(*void, 0));
}

fn isNull(p: *void) bool {
    return @ptrToInt(p) == 0;
}

fn closeHandleValue(v: u32) void {
    if (v == 0 or v == 0xFFFFFFFF) return;
    _ = os.closeHandle(@intToPtr(*void, @intCast(usize, v)));
}

fn readU32(p: [*]const u8) u32 {
    var b0: u32 = @intCast(u32, p[0]);
    var b1: u32 = @intCast(u32, p[1]);
    var b2: u32 = @intCast(u32, p[2]);
    var b3: u32 = @intCast(u32, p[3]);
    return b0 | (b1 << @intCast(u32, 8)) | (b2 << @intCast(u32, 16)) | (b3 << @intCast(u32, 24));
}

fn readU16(p: [*]const u8) u32 {
    var b0: u32 = @intCast(u32, p[0]);
    var b1: u32 = @intCast(u32, p[1]);
    return b0 | (b1 << @intCast(u32, 8));
}

fn writeU32(p: [*]u8, v: u32) void {
    p[0] = @intCast(u8, v & @intCast(u32, 0xff));
    p[1] = @intCast(u8, (v >> @intCast(u32, 8)) & @intCast(u32, 0xff));
    p[2] = @intCast(u8, (v >> @intCast(u32, 16)) & @intCast(u32, 0xff));
    p[3] = @intCast(u8, v >> @intCast(u32, 24));
}

fn appendChar(out: []u8, pos: *usize, c: u8) void {
    if (pos.* >= out.len) return;
    out[pos.*] = c;
    pos.* += 1;
}

fn appendSlice(out: []u8, pos: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) appendChar(out, pos, s[i]);
}

fn hexChar(nib: u32) u8 {
    if (nib < 10) return @intCast(u8, @intCast(u32, '0') + nib);
    return @intCast(u8, @intCast(u32, 'a') + nib - 10);
}

fn appendHex32(out: []u8, pos: *usize, v: u32) void {
    appendSlice(out, pos, "0x");
    var shift: i32 = 28;
    while (shift >= 0) : (shift -= 4) {
        const nib: u32 = (v >> @intCast(u32, shift)) & 15;
        appendChar(out, pos, hexChar(nib));
    }
}

fn appendDecU32(out: []u8, pos: *usize, v: u32) void {
    if (v == 0) {
        appendChar(out, pos, '0');
        return;
    }
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var x: u32 = v;
    while (x > 0) : (x = x / 10) {
        tmp[n] = @intCast(u8, @intCast(u32, '0') + (x % 10));
        n += 1;
    }
    var i: usize = n;
    while (i > 0) : (i -= 1) appendChar(out, pos, tmp[i - 1]);
}

fn logWrite(st: *State, s: []const u8) void {
    file_mod.write(&st.log, s) catch {};
}

fn logFlush(st: *State) void {
    file_mod.flush(&st.log) catch {};
}

fn logLine(st: *State, s: []const u8) void {
    logWrite(st, s);
    logWrite(st, "\n");
    logFlush(st);
}

fn emitLine(st: *State, s: []const u8) void {
    logLine(st, s);
}

fn logLaunch(st: *State, target: []const u8, cmd: []const u8) void {
    logWrite(st, "target=");
    logWrite(st, target);
    logWrite(st, "\n");
    logWrite(st, "command=");
    logWrite(st, cmd);
    logWrite(st, "\n");
    logFlush(st);
}

fn appendCmdToken(cmd: *[CMD_MAX]u8, n: *usize, s: []const u8) void {
    var need_quote: bool = s.len == @intCast(usize, 0);
    var i: usize = @intCast(usize, 0);
    while (i < s.len) : (i += 1) {
        if (s[i] == ' ' or s[i] == '\t' or s[i] == '"') need_quote = true;
    }
    if (!need_quote) {
        i = @intCast(usize, 0);
        while (i < s.len and n.* + 1 < cmd.len) : (i += 1) {
            cmd[n.*] = s[i];
            n.* += 1;
        }
        return;
    }
    if (n.* + 1 < cmd.len) {
        cmd[n.*] = '"';
        n.* += 1;
    }
    var backslashes: usize = @intCast(usize, 0);
    i = @intCast(usize, 0);
    while (i < s.len) : (i += 1) {
        var c = s[i];
        if (c == '\\') {
            backslashes += 1;
        } else if (c == '"') {
            var b: usize = @intCast(usize, 0);
            while (b < backslashes * 2 + 1 and n.* + 1 < cmd.len) : (b += 1) {
                cmd[n.*] = '\\';
                n.* += 1;
            }
            if (n.* + 1 < cmd.len) {
                cmd[n.*] = '"';
                n.* += 1;
            }
            backslashes = @intCast(usize, 0);
        } else {
            while (backslashes > 0 and n.* + 1 < cmd.len) {
                cmd[n.*] = '\\';
                n.* += 1;
                backslashes -= 1;
            }
            if (n.* + 1 < cmd.len) {
                cmd[n.*] = c;
                n.* += 1;
            }
            backslashes = @intCast(usize, 0);
        }
    }
    var t: usize = @intCast(usize, 0);
    while (t < backslashes * 2 and n.* + 1 < cmd.len) : (t += 1) {
        cmd[n.*] = '\\';
        n.* += 1;
    }
    if (n.* + 1 < cmd.len) {
        cmd[n.*] = '"';
        n.* += 1;
    }
}

fn defaultTarget(out: []u8) ?[]u8 {
    var exe_buf: [TARGET_MAX]u8 = undefined;
    const mp = os.modulePath(exe_buf[0..]) orelse return null;
    var last_sep: usize = 0;
    var found_sep: bool = false;
    var i: usize = 0;
    while (i < mp.len) : (i += 1) {
        if (mp[i] == '\\' or mp[i] == '/') {
            last_sep = i;
            found_sep = true;
        }
    }
    var n: usize = 0;
    if (found_sep) {
        var k: usize = 0;
        while (k <= last_sep) : (k += 1) {
            if (n >= out.len) return null;
            out[n] = mp[k];
            n += 1;
        }
    }
    const name: []const u8 = "under.exe";
    var j: usize = 0;
    while (j < name.len) : (j += 1) {
        if (n >= out.len) return null;
        out[n] = name[j];
        n += 1;
    }
    return out[0..n];
}

fn addDll(st: *State, base: u32) void {
    if (base == 0) return;
    var i: usize = 0;
    while (i < st.dll_n) : (i += 1) {
        if (st.dlls[i].base == base) {
            st.dlls[i].active = true;
            return;
        }
    }
    if (st.dll_n >= MAX_DLLS) return;
    st.dlls[st.dll_n] = Dll{ .base = base, .active = true };
    st.dll_n += 1;
}

fn removeDll(st: *State, base: u32) void {
    var i: usize = 0;
    while (i < st.dll_n) : (i += 1) {
        if (st.dlls[i].base == base and st.dlls[i].active) {
            st.dlls[i].active = false;
            return;
        }
    }
}

fn nearestBase(st: *const State, addr: u32) u32 {
    var best: u32 = 0;
    if (st.process_base != 0 and st.process_base <= addr) best = st.process_base;
    var i: usize = 0;
    while (i < st.dll_n) : (i += 1) {
        if (st.dlls[i].active) {
            const b = st.dlls[i].base;
            if (b != 0 and b <= addr and b > best) best = b;
        }
    }
    return best;
}

fn readRemoteU32(st: *State, addr: u32, out: *u32) bool {
    if (isNull(st.process)) return false;
    if (addr > 0xFFFFFFFB) return false;
    var raw: [4]u8 = undefined;
    if (os.readProcessMemory(st.process, @intToPtr(*const void, @intCast(usize, addr)), @ptrCast(*void, &raw[0]), 4) == 0) return false;
    out.* = readU32(@ptrCast([*]const u8, &raw[0]));
    return true;
}

fn logProcess(st: *State) void {
    var buf: [LINE_MAX]u8 = undefined;
    var p: usize = 0;
    appendSlice(buf[0..], &p, "process pid=");
    appendDecU32(buf[0..], &p, st.pid);
    appendSlice(buf[0..], &p, " base=");
    appendHex32(buf[0..], &p, st.process_base);
    emitLine(st, buf[0..p]);
}

fn logDll(st: *State, base: u32) void {
    var buf: [LINE_MAX]u8 = undefined;
    var p: usize = 0;
    appendSlice(buf[0..], &p, "dll base=");
    appendHex32(buf[0..], &p, base);
    emitLine(st, buf[0..p]);
}

fn logUnload(st: *State, base: u32) void {
    var buf: [LINE_MAX]u8 = undefined;
    var p: usize = 0;
    appendSlice(buf[0..], &p, "unload base=");
    appendHex32(buf[0..], &p, base);
    emitLine(st, buf[0..p]);
}

fn logException(st: *State, first: u32, code: u32, addr: u32) void {
    var buf: [LINE_MAX]u8 = undefined;
    var p: usize = 0;
    appendSlice(buf[0..], &p, "exception first=");
    appendDecU32(buf[0..], &p, first);
    appendSlice(buf[0..], &p, " code=");
    appendHex32(buf[0..], &p, code);
    appendSlice(buf[0..], &p, " addr=");
    appendHex32(buf[0..], &p, addr);
    emitLine(st, buf[0..p]);
}

fn logRegisters(st: *State, eip: u32, esp: u32, ebp: u32, eflags: u32, eax: u32, ebx: u32, ecx: u32, edx: u32, esi: u32, edi: u32) void {
    var buf: [LINE_MAX]u8 = undefined;
    var p: usize = 0;
    appendSlice(buf[0..], &p, "eip=");
    appendHex32(buf[0..], &p, eip);
    appendSlice(buf[0..], &p, " esp=");
    appendHex32(buf[0..], &p, esp);
    appendSlice(buf[0..], &p, " ebp=");
    appendHex32(buf[0..], &p, ebp);
    appendSlice(buf[0..], &p, " eflags=");
    appendHex32(buf[0..], &p, eflags);
    appendSlice(buf[0..], &p, " eax=");
    appendHex32(buf[0..], &p, eax);
    appendSlice(buf[0..], &p, " ebx=");
    appendHex32(buf[0..], &p, ebx);
    appendSlice(buf[0..], &p, " ecx=");
    appendHex32(buf[0..], &p, ecx);
    appendSlice(buf[0..], &p, " edx=");
    appendHex32(buf[0..], &p, edx);
    appendSlice(buf[0..], &p, " esi=");
    appendHex32(buf[0..], &p, esi);
    appendSlice(buf[0..], &p, " edi=");
    appendHex32(buf[0..], &p, edi);
    emitLine(st, buf[0..p]);
}

fn logStack(st: *State, esp: u32) void {
    var words: [STACK_WORDS_MAX]u32 = undefined;
    var n: usize = 0;
    if (esp != 0 and esp <= 0xFFFFFFFB) {
        var i: usize = 0;
        while (i < STACK_WORDS_MAX) : (i += 1) {
            const off: u32 = @intCast(u32, i * 4);
            const addr: u32 = esp +% off;
            if (i != 0 and addr < esp) break;
            var v: u32 = 0;
            if (!readRemoteU32(st, addr, &v)) break;
            words[n] = v;
            n += 1;
        }
    }
    var buf: [LINE_MAX]u8 = undefined;
    var p: usize = 0;
    appendSlice(buf[0..], &p, "stack=");
    if (n == 0) {
        appendChar(buf[0..], &p, '?');
    } else {
        var i: usize = 0;
        while (i < n) : (i += 1) {
            if (i != 0) appendChar(buf[0..], &p, ' ');
            appendHex32(buf[0..], &p, words[i]);
        }
    }
    emitLine(st, buf[0..p]);
}

fn logBtFrame(st: *State, idx: u32, ret_addr: u32) void {
    var buf: [LINE_MAX]u8 = undefined;
    var p: usize = 0;
    appendSlice(buf[0..], &p, "bt");
    appendDecU32(buf[0..], &p, idx);
    appendSlice(buf[0..], &p, "=");
    appendHex32(buf[0..], &p, ret_addr);
    const base = nearestBase(st, ret_addr);
    if (base != 0) {
        appendSlice(buf[0..], &p, " base=");
        appendHex32(buf[0..], &p, base);
        appendSlice(buf[0..], &p, " off=");
        appendHex32(buf[0..], &p, ret_addr -% base);
    }
    emitLine(st, buf[0..p]);
}

fn logBt(st: *State, ebp: u32) void {
    var walk_ebp: u32 = ebp;
    var frame_i: usize = 0;
    while (frame_i < BT_FRAMES_MAX) : (frame_i += 1) {
        if (walk_ebp == 0 or walk_ebp > 0xFFFFFFF7) break;
        var next_ebp: u32 = 0;
        var ret_addr: u32 = 0;
        if (!readRemoteU32(st, walk_ebp, &next_ebp)) break;
        if (!readRemoteU32(st, walk_ebp + 4, &ret_addr)) break;
        if (ret_addr == 0) break;
        logBtFrame(st, @intCast(u32, frame_i), ret_addr);
        if (next_ebp == 0 or next_ebp <= walk_ebp) break;
        walk_ebp = next_ebp;
    }
}

fn logFault(st: *State, fault_addr: u32) void {
    var buf: [LINE_MAX]u8 = undefined;
    var p: usize = 0;
    appendSlice(buf[0..], &p, "fault addr=");
    appendHex32(buf[0..], &p, fault_addr);
    const base = nearestBase(st, fault_addr);
    if (base != 0) {
        appendSlice(buf[0..], &p, " base=");
        appendHex32(buf[0..], &p, base);
        appendSlice(buf[0..], &p, " off=");
        appendHex32(buf[0..], &p, fault_addr -% base);
    }
    emitLine(st, buf[0..p]);
}

fn dumpContext(st: *State, fault_addr: u32) void {
    var ctx: [716]u8 = undefined;
    var i: usize = 0;
    while (i < 716) : (i += 1) ctx[i] = 0;
    writeU32(@ptrCast([*]u8, &ctx[0]), CONTEXT_FULL);
    if (!isNull(st.thread) and os.getThreadContext(st.thread, @ptrCast(*void, &ctx[0])) != 0) {
        const eax = readU32(@ptrCast([*]const u8, &ctx[CTX_EAX]));
        const ecx = readU32(@ptrCast([*]const u8, &ctx[CTX_ECX]));
        const edx = readU32(@ptrCast([*]const u8, &ctx[CTX_EDX]));
        const ebx = readU32(@ptrCast([*]const u8, &ctx[CTX_EBX]));
        const esp = readU32(@ptrCast([*]const u8, &ctx[CTX_ESP]));
        const ebp = readU32(@ptrCast([*]const u8, &ctx[CTX_EBP]));
        const esi = readU32(@ptrCast([*]const u8, &ctx[CTX_ESI]));
        const edi = readU32(@ptrCast([*]const u8, &ctx[CTX_EDI]));
        const eip = readU32(@ptrCast([*]const u8, &ctx[CTX_EIP]));
        const eflags = readU32(@ptrCast([*]const u8, &ctx[CTX_EFLAGS]));
        logRegisters(st, eip, esp, ebp, eflags, eax, ebx, ecx, edx, esi, edi);
        logStack(st, esp);
        logBt(st, ebp);
    } else {
        logLine(st, "context_failed");
    }
    logFault(st, fault_addr);
}

fn closeDebugHandles(st: *State) void {
    if (!isNull(st.process)) {
        _ = os.closeHandle(st.process);
        st.process = nullVoid();
    }
    if (!isNull(st.thread)) {
        _ = os.closeHandle(st.thread);
        st.thread = nullVoid();
    }
}

fn finish(st: *State, code: i32) void {
    logFlush(st);
    file_mod.close(&st.log);
    io.write("w_sfdbg: log=sfdbg.log exit=");
    io.printInt(code);
    io.write("\n");
    os.exit(code);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    var arena_buf: [256]u8 = undefined;
    var log_arena = arena_mod.init(arena_buf[0..]);
    var st: State = undefined;
    st.log = file_mod.open(&log_arena, "sfdbg.log", file_mod.Mode.Write) catch {
        io.write("w_sfdbg: cannot open sfdbg.log\n");
        os.exit(1);
        return;
    };
    st.process = nullVoid();
    st.thread = nullVoid();
    st.pid = 0;
    st.tid = 0;
    st.process_base = 0;
    st.skip_loader_bp = true;
    st.dll_n = 0;

    var target_buf: [TARGET_MAX]u8 = undefined;
    var target: []const u8 = "";
    var args_start: usize = 1;
    const nargs = os.argc();
    var explicit_target = false;
    if (nargs >= 2) {
        const a1 = os.argv(1);
        if (a1.len == 0 or a1[0] != '-') explicit_target = true;
    }
    if (explicit_target) {
        target = os.argv(1);
        args_start = 2;
    } else {
        if (defaultTarget(target_buf[0..])) |t| {
            target = t;
        } else {
            logLine(&st, "module_path_failed");
            finish(&st, 1);
            return;
        }
        args_start = 1;
    }

    var cmd: [CMD_MAX]u8 = undefined;
    var cn: usize = 0;
    appendCmdToken(&cmd, &cn, target);
    var ai: usize = args_start;
    while (ai < nargs) : (ai += 1) {
        if (cn + 1 >= cmd.len) break;
        cmd[cn] = ' ';
        cn += 1;
        appendCmdToken(&cmd, &cn, os.argv(ai));
    }
    cmd[cn] = 0;
    logLaunch(&st, target, cmd[0..cn]);

    var startup: [68]u8 = undefined;
    var k: usize = 0;
    while (k < 68) : (k += 1) startup[k] = 0;
    writeU32(@ptrCast([*]u8, &startup[0]), 68);
    var info: [16]u8 = undefined;
    k = 0;
    while (k < 16) : (k += 1) info[k] = 0;

    if (os.createProcessA(nullConst(), @ptrCast([*]u8, &cmd[0]), @ptrCast(*void, &startup[0]), @ptrCast(*void, &info[0])) == 0) {
        logLine(&st, "launch_failed");
        io.write("w_sfdbg: cannot launch ");
        io.write(target);
        io.write("\n");
        finish(&st, 1);
        return;
    }
    st.process = @intToPtr(*void, readU32(@ptrCast([*]const u8, &info[0])));
    st.thread = @intToPtr(*void, readU32(@ptrCast([*]const u8, &info[4])));
    st.pid = readU32(@ptrCast([*]const u8, &info[8]));
    st.tid = readU32(@ptrCast([*]const u8, &info[12]));

    while (true) {
        var ev: [96]u8 = undefined;
        var z: usize = 0;
        while (z < 96) : (z += 1) ev[z] = 0;
        if (os.waitForDebugEvent(@ptrCast(*void, &ev[0]), 50) == 0) continue;
        const ep: [*]const u8 = @ptrCast([*]const u8, &ev[0]);
        const code = readU32(ep);
        st.pid = readU32(ep + 4);
        st.tid = readU32(ep + 8);

        if (code == CREATE_PROCESS_DEBUG_EVENT) {
            const file_handle = readU32(ep + 12);
            const new_process = readU32(ep + 16);
            const new_thread = readU32(ep + 20);
            if (!isNull(st.process) and @ptrToInt(st.process) != @intCast(usize, new_process)) {
                _ = os.closeHandle(st.process);
            }
            if (!isNull(st.thread) and @ptrToInt(st.thread) != @intCast(usize, new_thread)) {
                _ = os.closeHandle(st.thread);
            }
            st.process = @intToPtr(*void, @intCast(usize, new_process));
            st.thread = @intToPtr(*void, @intCast(usize, new_thread));
            st.process_base = readU32(ep + 24);
            closeHandleValue(file_handle);
            logProcess(&st);
            _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
            continue;
        }
        if (code == CREATE_THREAD_DEBUG_EVENT) {
            var buf: [LINE_MAX]u8 = undefined;
            var p: usize = 0;
            appendSlice(buf[0..], &p, "create_thread tid=");
            appendDecU32(buf[0..], &p, st.tid);
            emitLine(&st, buf[0..p]);
            _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
            continue;
        }
        if (code == EXIT_THREAD_DEBUG_EVENT) {
            var buf: [LINE_MAX]u8 = undefined;
            var p: usize = 0;
            appendSlice(buf[0..], &p, "exit_thread tid=");
            appendDecU32(buf[0..], &p, st.tid);
            emitLine(&st, buf[0..p]);
            _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
            continue;
        }
        if (code == LOAD_DLL_DEBUG_EVENT) {
            const file_handle = readU32(ep + 12);
            const base = readU32(ep + 16);
            closeHandleValue(file_handle);
            addDll(&st, base);
            logDll(&st, base);
            _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
            continue;
        }
        if (code == UNLOAD_DLL_DEBUG_EVENT) {
            const base = readU32(ep + 12);
            removeDll(&st, base);
            logUnload(&st, base);
            _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
            continue;
        }
        if (code == OUTPUT_DEBUG_STRING_EVENT) {
            const slen = readU16(ep + 18);
            var buf: [LINE_MAX]u8 = undefined;
            var p: usize = 0;
            appendSlice(buf[0..], &p, "debug_string len=");
            appendDecU32(buf[0..], &p, slen);
            emitLine(&st, buf[0..p]);
            _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
            continue;
        }
        if (code == RIP_EVENT) {
            const rerr = readU32(ep + 12);
            const rtype = readU32(ep + 16);
            var buf: [LINE_MAX]u8 = undefined;
            var p: usize = 0;
            appendSlice(buf[0..], &p, "rip error=");
            appendDecU32(buf[0..], &p, rerr);
            appendSlice(buf[0..], &p, " type=");
            appendHex32(buf[0..], &p, rtype);
            emitLine(&st, buf[0..p]);
            _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
            continue;
        }
        if (code == EXIT_PROCESS_DEBUG_EVENT) {
            const exit_code = readU32(ep + 12);
            var buf: [LINE_MAX]u8 = undefined;
            var p: usize = 0;
            appendSlice(buf[0..], &p, "exit code=");
            appendDecU32(buf[0..], &p, exit_code);
            emitLine(&st, buf[0..p]);
            _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
            closeDebugHandles(&st);
            var rc: i32 = 1;
            if (exit_code == 0) rc = 0;
            finish(&st, rc);
            return;
        }
        if (code == EXCEPTION_DEBUG_EVENT) {
            const exc_code = readU32(ep + 12);
            const addr = readU32(ep + 24);
            const first_chance = readU32(ep + 92);
            var first_flag: u32 = 0;
            if (first_chance != 0) first_flag = 1;
            if (exc_code == EXCEPTION_BREAKPOINT and st.skip_loader_bp and first_flag == 1) {
                st.skip_loader_bp = false;
                logLine(&st, "loader_breakpoint");
                _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
                continue;
            }
            if (exc_code == EXCEPTION_SINGLE_STEP) {
                logException(&st, first_flag, exc_code, addr);
                _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
                continue;
            }
            logException(&st, first_flag, exc_code, addr);
            dumpContext(&st, addr);
            if (!isNull(st.process)) {
                _ = os.terminateProcess(st.process, 1);
            }
            logLine(&st, "terminated_after_exception=1");
            _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
            closeDebugHandles(&st);
            finish(&st, 1);
            return;
        }
        var buf: [LINE_MAX]u8 = undefined;
        var p: usize = 0;
        appendSlice(buf[0..], &p, "event code=");
        appendDecU32(buf[0..], &p, code);
        emitLine(&st, buf[0..p]);
        _ = os.continueDebugEvent(st.pid, st.tid, DBG_CONTINUE);
    }
}
