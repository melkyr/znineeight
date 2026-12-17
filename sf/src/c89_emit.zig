const pal = @import("pal.zig");
const TypeRegistry = @import("type_registry.zig").TypeRegistry;
const TypeKind = @import("type_registry.zig").TypeKind;
const StringInterner = @import("string_interner.zig").StringInterner;
const DiagnosticCollector = @import("diagnostics.zig").DiagnosticCollector;
const diag_mod = @import("diagnostics.zig");
const LirInst = @import("lir.zig").LirInst;
const SwitchCaseArrayList = @import("lir.zig").SwitchCaseArrayList;
const U32ArrayList = @import("growable_array.zig").U32ArrayList;
const U64ToU32Map = @import("util/hash.zig").U64ToU32Map;
const U32ToU32Map = @import("util/hash.zig").U32ToU32Map;
const alloc_mod = @import("allocator.zig");
const Sand = @import("allocator.zig").Sand;
const hash_mod = @import("util/hash.zig");
const interner_mod = @import("string_interner.zig");
const type_mod = @import("type_registry.zig");
const mr_mod = @import("module_registry.zig");
const cinclude = @import("cinclude.zig");
const nm_mod = @import("name_mangler.zig");
const c89_plan = @import("c89_plan.zig");
const const_init_eval = @import("const_init_eval.zig");

const type_resolver = @import("type_resolver.zig");
const itoa_mod = @import("util/itoa.zig");
const format_mod = @import("util/format.zig");
const mem_mod = @import("util/mem.zig");
const TypeResolver = type_resolver.TypeResolver;
const sym_reg = @import("symbol_registrator.zig");
const lir_mod = @import("lir.zig");
const LirFunction = @import("lir.zig").LirFunction;
const LirParam = @import("lir.zig").LirParam;
const lir_stream_mod = @import("lir_stream.zig");
const spill_mod = @import("spill_store.zig");
const lir_opt_mod = @import("lir_opt_pass.zig");
const emit_support = @import("emit_support.zig");
const debug_map = @import("debug_map.zig");
const sm_mod = @import("source_manager.zig");

pub const WinProfile = enum(u8) {
    win9x,
    nt,
};

pub const BufferedWriter = struct {
    buf: [4096]u8,
    pos: usize,
    fd: usize,
    // P3-M1: count of `\n` bytes written so far. 0-based; the active output
    // line is `line + 1`. The counter is output-neutral (no allocation).
    line: u32,
    // Windows text mode: normalize every written `\n` to `\r\n`. Enabled only
    // for .bat writers (and any future .lnk/.rsp writer); POSIX shell scripts
    // and C sources stay LF.
    crlf: u8,
};

pub fn bufferedWriterInit() BufferedWriter {
    return BufferedWriter{ .buf = undefined, .pos = @intCast(usize, 0), .fd = @intCast(usize, 1), .line = @intCast(u32, 0), .crlf = @intCast(u8, 0) };
}

pub fn bufferedWriterInitFd(fd: usize) BufferedWriter {
    return BufferedWriter{ .buf = undefined, .pos = @intCast(usize, 0), .fd = fd, .line = @intCast(u32, 0), .crlf = @intCast(u8, 0) };
}

// Windows-facing text artifacts (.bat) are CRLF. A dedicated constructor keeps
// the ~40 generated-script template literals untouched.
pub fn bufferedWriterInitFdCrlf(fd: usize) BufferedWriter {
    return BufferedWriter{ .buf = undefined, .pos = @intCast(usize, 0), .fd = fd, .line = @intCast(u32, 0), .crlf = @intCast(u8, 1) };
}

pub fn bufferedWriterFlush(self: *BufferedWriter) void {
    if (self.pos == @intCast(usize, 0)) return;
    if (self.fd == @intCast(usize, 0xFFFFFFFF)) {
        // Scratch text sinks must fit their fixed buffer; never write to a
        // sentinel fd or silently drop the prefix.
        @panic("internal: scratch text buffer overflow");
    }
    var fp_m: []const u8 = "FL:p"; pal.markerWriteInt(fp_m, @intCast(u32, self.pos));
    pal.fileWrite(self.fd, self.buf[0..self.pos]);
    self.pos = @intCast(usize, 0);
    var fe_m: []const u8 = "FE:p"; pal.measureMarkerWriteInt(fe_m, @intCast(u32, self.pos));
}

 pub fn bufferedWriterWrite(self: *BufferedWriter, data: []const u8) void {
    if (self.crlf != @intCast(u8, 0)) {
        var ci: usize = @intCast(usize, 0);
        while (ci < data.len) : (ci += @intCast(usize, 1)) {
            var cb = data[ci];
            if (cb == @intCast(u8, '\n')) bufferedWriterWriteByte(self, @intCast(u8, '\r'));
            bufferedWriterWriteByte(self, cb);
        }
        return;
    }
    var remaining = data;
    while (remaining.len > @intCast(usize, 0)) {
        var space = 4096 - self.pos;
        var copy_len = if (remaining.len < space) remaining.len else space;
        var i: usize = @intCast(usize, 0);
        while (i < copy_len) : (i += @intCast(usize, 1)) {
            self.buf[self.pos + i] = remaining[i];
            if (remaining[i] == @intCast(u8, '\n')) self.line += @intCast(u32, 1);
        }
        self.pos += copy_len;
        remaining = remaining[copy_len..];
        if (self.pos == 4096) bufferedWriterFlush(self);
    }
}

pub fn bufferedWriterWriteByte(self: *BufferedWriter, byte: u8) void {
    if (self.pos == 4096) bufferedWriterFlush(self);
    self.buf[self.pos] = byte;
    self.pos += @intCast(usize, 1);
    if (byte == @intCast(u8, '\n')) self.line += @intCast(u32, 1);
}

pub fn bufferedWriterWriteIndent(self: *BufferedWriter, level: u32) void {
    var total: u32 = level * @intCast(u32, 4);
    var i: u32 = @intCast(u32, 0);
    while (i < total) : (i += @intCast(u32, 1)) {
    if (self.pos == 4096) bufferedWriterFlush(self);
        self.buf[self.pos] = @intCast(u8, ' ');
        self.pos += @intCast(usize, 1);
    }
}

fn dbgPrintU32(val: u32) void {
    var buf: [20]u8 = undefined;
    var len = itoa_mod.itoa(val, buf[0..]);
    var sbase: usize = @intCast(usize, 19) - @intCast(usize, len);
    var send: usize = @intCast(usize, 19);
    pal.markerWrite(buf[sbase .. send]);
}

// P1 (emitter sanitization): the minting authority lives in name_mangler.zig.
// These thin pub forwarders are the emitter's compatibility surface for
// external callers (main.zig's emission phase, sf/src/tests/test_name_mangle_bin.zig);
// the minting LOGIC exists only in name_mangler.zig.
pub const NameMangler = nm_mod.NameMangler;

pub fn nameManglerInit(interner: *StringInterner, alloc: *Sand, cache_hint: usize) NameMangler {
    return nm_mod.nameManglerInit(interner, alloc, cache_hint);
}

pub fn nameManglerMangle(self: *NameMangler, name_id: u32, kind: u8, module_id: u32) u32 {
    return nm_mod.nameManglerMangle(self, name_id, kind, module_id);
}

pub fn nameManglerMangleGlobal(self: *NameMangler, registry: *TypeRegistry, name_id: u32, module_id: u32, type_id: u32) u32 {
    return nm_mod.nameManglerMangleGlobal(self, registry, name_id, module_id, type_id);
}

// D1-3: the single "is this the entry point name `main`" truth table. Used by
// the module-file main-wrapper guard, the single-file main-wrapper guard, and
// emitMainWrapper itself.
fn isMainName(name: []const u8) u8 {
    if (name.len != @intCast(usize, 4)) return @intCast(u8, 0);
    if (name[0] == 'm' and name[1] == 'a' and name[2] == 'i' and name[3] == 'n') return @intCast(u8, 1);
    return @intCast(u8, 0);
}

fn isBasePtrToArray(emitter: *C89Emitter, base_temp: u32) u8 {
    var btid = emitter.current_fn.hoisted_temps.items[@intCast(usize, base_temp)].type_id;
    if (ptrPointeeIfArray(emitter, btid) != @intCast(u32, 0)) return @intCast(u8, 1);
    return @intCast(u8, 0);
}

// I/F-GLOBVAR: a module-level `var` array must never be lowered to a stack temp that
// copies the whole global. When the emitted C89 array temp would exceed this many bytes,
// the load_global result temp is aliased straight to the global (resolveTempName -> global
// name) and neither the stack declaration nor the dead copy loop is emitted. 2 MiB is a safe
// ceiling for any single stack frame; the only currently-GREEN programs carrying module-level
// var arrays (mud [2]Room, lisp [131072]u64) stay below it, so byte-identity is preserved.
const GLOBVAR_MAX_STACK_ARRAY_BYTES: u64 = 2097152;

fn globvarTypeScalarSize(emitter: *C89Emitter, tid: u32) u64 {
    if (tid == type_mod.TYPE_U8 or tid == type_mod.TYPE_I8 or tid == type_mod.TYPE_BOOL or tid == type_mod.TYPE_C_CHAR) return @intCast(u64, 1);
    if (tid == type_mod.TYPE_U16 or tid == type_mod.TYPE_I16) return @intCast(u64, 2);
    if (tid == type_mod.TYPE_U32 or tid == type_mod.TYPE_I32 or tid == type_mod.TYPE_F32 or tid == type_mod.TYPE_USIZE or tid == type_mod.TYPE_ISIZE) return @intCast(u64, 4);
    if (tid == type_mod.TYPE_U64 or tid == type_mod.TYPE_I64 or tid == type_mod.TYPE_F64) return @intCast(u64, 8);
    if (@intCast(usize, tid) >= emitter.registry.types_len) return @intCast(u64, 1);
    var gv_ty = emitter.registry.types_items[@intCast(usize, tid)];
    var gv_k = gv_ty.kind;
    if (gv_k == type_mod.TypeKind.ptr_type or gv_k == type_mod.TypeKind.many_ptr_type or gv_k == type_mod.TypeKind.slice_type or gv_k == type_mod.TypeKind.fn_type) return @intCast(u64, 4);
    if (gv_k == type_mod.TypeKind.array_type) {
        var gv_ap = emitter.registry.array_items[@intCast(usize, gv_ty.payload_idx)];
        return @intCast(u64, gv_ap.length) * globvarTypeScalarSize(emitter, gv_ap.elem);
    }
    if (gv_ty.size != @intCast(u32, 0)) return @intCast(u64, gv_ty.size);
    return @intCast(u64, 1);
}

fn isLargeModuleVarArrayType(emitter: *C89Emitter, tid: u32) bool {
    if (tid == type_mod.TYPE_UNDEFINED) return false;
    if (@intCast(usize, tid) >= emitter.registry.types_len) return false;
    var gv_ty = emitter.registry.types_items[@intCast(usize, tid)];
    if (gv_ty.kind != type_mod.TypeKind.array_type) return false;
    return globvarTypeScalarSize(emitter, tid) > GLOBVAR_MAX_STACK_ARRAY_BYTES;
}

/// Emit indexed access in C89: `base[idx]` or `(*base)[idx]` depending on whether base is ptr-to-array.
/// kind: 0 = load (emit result = X;), 1 = assign (emit X = src;)
/// decay: (kind 0 only) the indexed element is itself a fixed array and the
/// result temp is a pointer to it, so emit the element ADDRESS instead of an
/// illegal array-to-array copy. 1 = base is a decayed multi-dimensional row
/// pointer (`&(*base)[idx]`); 2 = base's indexed element is the array itself
/// (`&base[idx]`, also correct for a genuine `*[N]T`); 3 = the result temp is
/// an array value, so byte-copy the element array into it (by-value `for` item).
fn emitBaseIdxAccess(emitter: *C89Emitter, base_temp: u32, idx_temp: u32, name_or_src: []const u8, kind: u8, decay: u8, result_temp: u32) void {
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var base_name = resolveTempName(emitter, base_temp);
    var idx_name = resolveTempName(emitter, idx_temp);
    var is_ptr_arr = isBasePtrToArray(emitter, base_temp);
    if (kind == @intCast(u8, 0) and decay == @intCast(u8, 3)) {
        // Task 2g-F/F10: copy the indexed fixed-array ELEMENT into the
        // array-typed result temp (the by-value `for |row|` item) through the
        // shared forced-byte authority with explicit `.stored`.
        var d3_src: BufferedWriter = bufferedWriterInitFd(@intCast(usize, 0xFFFFFFFF));
        d3_src.pos = @intCast(usize, 0);
        bufferedWriterWrite(&d3_src, base_name);
        var d3d: []const u8 = "["; bufferedWriterWrite(&d3_src, d3d);
        bufferedWriterWrite(&d3_src, idx_name);
        var d3e: []const u8 = "]"; bufferedWriterWrite(&d3_src, d3e);
        var d3_tid = hoistedTypeOf(emitter, result_temp);
        emitArrayForcedByteCopy(emitter, d3_tid, name_or_src, d3_src.buf[0..d3_src.pos], .stored, "_i");
        return;
    }
    if (kind == @intCast(u8, 0)) {
        // load: result = (*base)[idx]; or result = base[idx];
        bufferedWriterWrite(&emitter.writer, name_or_src);   // result name
        var eq: []const u8 = " = ";
        bufferedWriterWrite(&emitter.writer, eq);
        if (decay == @intCast(u8, 1)) {
            var d1a: []const u8 = "&(*"; bufferedWriterWrite(&emitter.writer, d1a);
            bufferedWriterWrite(&emitter.writer, base_name);
            var d1b: []const u8 = ")["; bufferedWriterWrite(&emitter.writer, d1b);
        } else if (decay == @intCast(u8, 2)) {
            var d2a: []const u8 = "&"; bufferedWriterWrite(&emitter.writer, d2a);
            bufferedWriterWrite(&emitter.writer, base_name);
            var d2b: []const u8 = "["; bufferedWriterWrite(&emitter.writer, d2b);
        } else if (is_ptr_arr == @intCast(u8, 1)) {
            var lp: []const u8 = "(*";  bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, base_name);
            var rp: []const u8 = ")["; bufferedWriterWrite(&emitter.writer, rp);
        } else {
            bufferedWriterWrite(&emitter.writer, base_name);
            var lb: []const u8 = "[";   bufferedWriterWrite(&emitter.writer, lb);
        }
        bufferedWriterWrite(&emitter.writer, idx_name);
        var rc: []const u8 = "];\n";    bufferedWriterWrite(&emitter.writer, rc);
    } else {
        // assign: (*base)[idx] = src; or base[idx] = src;
        if (is_ptr_arr == @intCast(u8, 1)) {
            var lp2: []const u8 = "(*"; bufferedWriterWrite(&emitter.writer, lp2);
            bufferedWriterWrite(&emitter.writer, base_name);
            var rp2: []const u8 = ")["; bufferedWriterWrite(&emitter.writer, rp2);
        } else {
            bufferedWriterWrite(&emitter.writer, base_name);
            var lb2: []const u8 = "[";  bufferedWriterWrite(&emitter.writer, lb2);
        }
        bufferedWriterWrite(&emitter.writer, idx_name);
        var eq2: []const u8 = "] = ";   bufferedWriterWrite(&emitter.writer, eq2);
        bufferedWriterWrite(&emitter.writer, name_or_src);   // src name
        var sc: []const u8 = ";\n";     bufferedWriterWrite(&emitter.writer, sc);
    }
}

const FieldDesignator = struct {
    found: u8,
    is_arr: u8,
    arr_tid: u32,
    cast_name: []const u8,
};

// Sink policy kept explicit where the historical `.assign_field` and
// `.store_field` paths genuinely differ; the resolution mechanism itself is
// shared below.
const FieldDesignatorRules = struct {
    mode: u32,
    tuple_manual: bool,
    tagged_payload_shape: bool,
    restrict_array_to_aggregate: bool,
    fallback_f_prefix: bool,
};

// Resolve the complete field designator once (base + accessor) into the
// caller's scratch sink, and return the field facts both array/scalar branches
// need. `.assign_field` and `.store_field` share this one resolver.
fn resolveFieldDesignator(writer: *BufferedWriter, emitter: *C89Emitter, base: []const u8, base_temp: u32, field_id: u32, src_temp: u32, field_name_id: u32, field_type_id: u32, rules: FieldDesignatorRules) FieldDesignator {
    var out = FieldDesignator{ .found = @intCast(u8, 0), .is_arr = @intCast(u8, 0), .arr_tid = @intCast(u32, 0xFFFFFFFF), .cast_name = "" };
    var base_ty = hoistedTypeOfInFn(emitter, base_temp);
    bufferedWriterWrite(writer, base);
    if (base_ty != type_mod.TYPE_UNDEFINED) {
        var bty: type_mod.Type = emitter.registry.types_items[@intCast(usize, base_ty)];
        if (rules.tuple_manual and bty.kind == TypeKind.tuple_type) {
            // Task 4 (z98-print-formatting): tuple elements have no source
            // name; the C field is `_<index>` (emitTupleType).
            var tup = emitter.registry.tup_items[@intCast(usize, bty.payload_idx)];
            if (@intCast(usize, field_id) < @intCast(usize, tup.elems_count)) {
                var tfd: [16]u8 = undefined;
                tfd[0] = @intCast(u8, '.');
                tfd[1] = @intCast(u8, '_');
                var tfdb: [16]u8 = undefined;
                var tfdl = itoa_mod.itoa(field_id, tfdb[0..]);
                var tfds: usize = @intCast(usize, 15) - @intCast(usize, tfdl);
                var tfi: usize = tfds;
                var tfp: usize = @intCast(usize, 2);
                while (tfi < @intCast(usize, 15) and tfp < @intCast(usize, 15)) : (tfi += 1) { tfd[tfp] = tfdb[tfi]; tfp += 1; }
                var tfe_tid: u32 = emitter.registry.xt_items[@intCast(usize, tup.elems_start) + @intCast(usize, field_id)];
                var tfe_ty = emitter.registry.types_items[@intCast(usize, tfe_tid)];
                var tname = interner_mod.stringInternerIntern(emitter.interner, tfd[0..tfp]);
                var tuple_name = interner_mod.stringInternerGet(emitter.interner, tname);
                out.found = @intCast(u8, 1);
                if (type_mod.typeRegistryIsPointer(emitter.registry, tfe_tid)) { out.cast_name = getCTypeName(emitter.registry, emitter.mangler, tfe_tid); }
                if (tfe_ty.kind == TypeKind.array_type) {
                    out.is_arr = @intCast(u8, 1);
                    out.arr_tid = tfe_tid;
                }
                bufferedWriterWrite(writer, tuple_name);
            }
        } else {
            // D7-1: value named / slice / tagged / ptr->struct all resolve
            // through the shared helper. P6: the field identity comes from the
            // recorded inst facts.
            if (resolveFieldAccess(writer, emitter.registry, emitter.interner, emitter.mangler, emitter.current_fn, base_ty, field_id, rules.mode, src_temp, field_name_id, field_type_id) != @intCast(u8, 0)) {
                out.found = @intCast(u8, 1);
                if (bty.kind == TypeKind.slice_type) {
                    if (field_id == type_mod.SLICE_FIELD_PTR) {
                        var efa_el = emitter.registry.slice_items[@intCast(usize, bty.payload_idx)].elem;
                        out.cast_name = ptrCTypeNameFromElem(emitter.registry, emitter.mangler, efa_el);
                    }
                } else if (field_type_id != @intCast(u32, 0) and (!rules.restrict_array_to_aggregate or bty.kind == TypeKind.struct_type or bty.kind == TypeKind.union_type or bty.kind == TypeKind.packed_union_type)) {
                    if (type_mod.typeRegistryIsPointer(emitter.registry, field_type_id)) { out.cast_name = getCTypeName(emitter.registry, emitter.mangler, field_type_id); }
                    var efa_fety: type_mod.Type = emitter.registry.types_items[@intCast(usize, field_type_id)];
                    if (efa_fety.kind == TypeKind.array_type) {
                        out.is_arr = @intCast(u8, 1);
                        out.arr_tid = field_type_id;
                    }
                }
            }
        }
        // A tagged-union array payload has no recorded field type; the matched
        // variant (recorded name) makes the source's array shape authoritative.
        if (rules.tagged_payload_shape and bty.kind == TypeKind.tagged_union_type and field_id == type_mod.TU_FIELD_PAYLOAD) {
            var tu_src_shape = arrayValueShapeOfTemp(emitter, src_temp);
            if (tu_src_shape != @intCast(u32, 0)) {
                if (field_name_id == @intCast(u32, 0)) {
                    var tu_msg: []const u8 = "internal: tagged-union array payload has no recorded variant";
                    emitArrayCopyIce(emitter, tu_msg);
                    return out;
                }
                out.is_arr = @intCast(u8, 1);
                out.arr_tid = tu_src_shape;
            }
        }
    }
    if (out.found == @intCast(u8, 0) and rules.fallback_f_prefix) {
        var fpb: []const u8 = ".f_";
        bufferedWriterWrite(writer, fpb);
        bfWriteU32(writer, field_id);
    }
    return out;
}

fn emitFieldAssign(writer: *BufferedWriter, indent_val: u32, registry: *TypeRegistry, mangler: *NameMangler, interner: *StringInterner, current_fn: *LirFunction, hoisted_temps_items: [*]lir_mod.TempDecl, hoisted_temps_len: usize, base: []const u8, base_temp: u32, field_id: u32, src: []const u8, src_temp: u32, field_name_id: u32, field_type_id: u32, emitter2: *C89Emitter) void {
    // Resolve the complete designator once (base + accessor) into a scratch
    // text sink. The array and scalar branches then reuse those exact bytes.
    var desig: BufferedWriter = bufferedWriterInitFd(@intCast(usize, 0xFFFFFFFF));
    desig.pos = @intCast(usize, 0);
    var fd_rules = FieldDesignatorRules{ .mode = @intCast(u32, 45), .tuple_manual = true, .tagged_payload_shape = true, .restrict_array_to_aggregate = true, .fallback_f_prefix = true };
    var fd = resolveFieldDesignator(&desig, emitter2, base, base_temp, field_id, src_temp, field_name_id, field_type_id, fd_rules);
    if (fd.is_arr != @intCast(u8, 0)) {
        // Task 4b-F/F10: an array-typed field initialized from an array value
        // is copied byte-wise (C89 forbids array assignment). Every non-array
        // source now fails closed; there is no silent zero-fill fallback.
        var af_not_msg: []const u8 = "internal: array field source is not an array value";
        var af_mm_msg: []const u8 = "internal: array field source shape mismatch";
        var af_form_msg: []const u8 = "internal: invalid array field source form";
        emitArrayDesignatorStore(emitter2, desig.buf[0..desig.pos], fd.arr_tid, src, src_temp, "_j", true, af_not_msg, af_mm_msg, af_form_msg);
    } else {
        var fa_cast: []const u8 = "";
        if (fd.cast_name.len != @intCast(usize, 0)) {
            var fa_src_ty: u32 = @intCast(u32, 0xFFFFFFFF);
            var fa_ssg: u8 = @intCast(u8, 0);
            if (getTempEffType(emitter2, src_temp, &fa_src_ty, &fa_ssg) == @intCast(u8, 1) and type_mod.typeRegistryIsIntKind(registry, fa_src_ty) != @intCast(u8, 0)) {
                fa_cast = fd.cast_name;
            }
        }
        bufferedWriterWrite(writer, desig.buf[0..desig.pos]);
        var sep2: []const u8 = " = "; bufferedWriterWrite(writer, sep2);
        if (fa_cast.len != @intCast(usize, 0)) {
            var fc0: []const u8 = "("; bufferedWriterWrite(writer, fc0);
            bufferedWriterWrite(writer, fa_cast);
            var fc1: []const u8 = ")"; bufferedWriterWrite(writer, fc1);
        }
        bufferedWriterWrite(writer, src);
        var sep3: []const u8 = ";\n"; bufferedWriterWrite(writer, sep3);
    }
}

// D7-2/D2-3: emit the tagged-union payload designator — SPELLS ONLY.
// P6 fix round 1 (Important 1): the variant-member pick (the old
// `hoisted_temps` scan for `src_temp`'s type + `fe_items` type-equality search)
// is deleted — the matched variant's name is the lowering-recorded
// `field_name_id` (recorded at the `lowerRecordFacts` funnel); the `._<sub>`
// index is read from the lowering-recorded `temp_variant_sub_field` map (keyed
// by the payload-side temp). `.payload.<variant-name>._<sub>` when the record
// carries a variant name, else the bare `.payload`. Shared by emitFieldAssign /
// .load_field / .store_field (each passes its own source/value/result temp).
fn emitVariantFieldPayload(writer: *BufferedWriter, mangler: *NameMangler, current_fn: *LirFunction, tu_tid: u32, src_temp: u32, variant_name_id: u32) void {
    if (variant_name_id != @intCast(u32, 0)) {
        var evp_pld: []const u8 = ".payload."; bufferedWriterWrite(writer, evp_pld);
        var evp_vname = nm_mod.nameManglerMintMember(mangler, variant_name_id, tu_tid);
        bufferedWriterWrite(writer, evp_vname);
        var evp_dot: []const u8 = "._"; bufferedWriterWrite(writer, evp_dot);
        var evp_sfe_idx: u32 = @intCast(u32, 0);
        if (hash_mod.u32ToU32MapGet(&current_fn.temp_variant_sub_field, src_temp)) |svi| { evp_sfe_idx = svi; }
        bfWriteU32(writer, evp_sfe_idx);
    } else {
        var evp_pn: []const u8 = ".payload"; bufferedWriterWrite(writer, evp_pn);
    }
}

// D7-1: resolve the C field-access designator (everything after the base
// expression) for `base_ty` + `field_id`, writing the exact bytes and
// returning 1 when a designator was produced, 0 when the caller must emit its
// own fallback (nothing is written on 0). `mode` selects the base kinds this
// call site accepts and its fallback-visibility; `payload_temp` is scanned by
// the tagged-union payload sub-helper. P6 (Decision-vs-spelling): the field's
// identity is a lowering-RECORDED fact (`field_name_id`/`field_type_id` on the
// inst) — the old `fe_items`-by-ordinal re-resolution is deleted; this helper
// SPELLS the designator only (the base-kind/mode dispatch and the bounds
// visibility policy are unchanged). Mode
// bits: 1 value named (struct/union/packed -> ".name"); 2 value tuple ("._N");
// 4 slice (".ptr"/".len"); 8 tagged union (".tag"/payload); 16 bounds-check the
// named/tuple index; 32 ptr -> struct ("->name"); 64 ptr -> union/packed;
// 128 ptr -> tuple ("->_N"); 256 ptr -> tagged tag ("->tag"); 512 arrow-only
// (addr_of_field: a value struct/union/tuple base is an address temp -> "->").
fn resolveFieldAccess(writer: *BufferedWriter, registry: *TypeRegistry, interner: *StringInterner, mangler: *NameMangler, current_fn: *LirFunction, base_ty: u32, field_id: u32, mode: u32, payload_temp: u32, field_name_id: u32, field_type_id: u32) u8 {
    var rfa_bty = registry.types_items[@intCast(usize, base_ty)];
    if ((mode & @intCast(u32, 512)) != @intCast(u32, 0)) {
        if (rfa_bty.kind == type_mod.TypeKind.struct_type) {
            var ar_r: []const u8 = "->"; bufferedWriterWrite(writer, ar_r);
            var ar_nm = nm_mod.nameManglerMintField(mangler, field_name_id, base_ty);
            bufferedWriterWrite(writer, ar_nm);
            return @intCast(u8, 1);
        }
        if (rfa_bty.kind == type_mod.TypeKind.union_type) {
            var au_r: []const u8 = "->"; bufferedWriterWrite(writer, au_r);
            var au_nm = nm_mod.nameManglerMintMember(mangler, field_name_id, base_ty);
            bufferedWriterWrite(writer, au_nm);
            return @intCast(u8, 1);
        }
        if (rfa_bty.kind == type_mod.TypeKind.tuple_type) {
            var at_r: []const u8 = "->_"; bufferedWriterWrite(writer, at_r);
            bfWriteU32(writer, field_id);
            return @intCast(u8, 1);
        }
        return @intCast(u8, 0);
    }
    if (rfa_bty.kind == type_mod.TypeKind.slice_type) {
        if ((mode & @intCast(u32, 4)) != @intCast(u32, 0)) {
            if (field_id == type_mod.SLICE_FIELD_PTR) { var rfa_sp: []const u8 = ".ptr"; bufferedWriterWrite(writer, rfa_sp); return @intCast(u8, 1); }
            if (field_id == type_mod.SLICE_FIELD_LEN) { var rfa_sl: []const u8 = ".len"; bufferedWriterWrite(writer, rfa_sl); return @intCast(u8, 1); }
        }
        return @intCast(u8, 0);
    }
    if (rfa_bty.kind == type_mod.TypeKind.tagged_union_type) {
        if ((mode & @intCast(u32, 8)) != @intCast(u32, 0)) {
            if (field_id == type_mod.TU_FIELD_TAG) { var rfa_tt: []const u8 = ".tag"; bufferedWriterWrite(writer, rfa_tt); return @intCast(u8, 1); }
            if (field_id == type_mod.TU_FIELD_PAYLOAD) { emitVariantFieldPayload(writer, mangler, current_fn, base_ty, payload_temp, field_name_id); return @intCast(u8, 1); }
        }
        return @intCast(u8, 0);
    }
    if (rfa_bty.kind == type_mod.TypeKind.ptr_type or rfa_bty.kind == type_mod.TypeKind.many_ptr_type) {
        var rp_pointee = registry.ptr_items[@intCast(usize, rfa_bty.payload_idx)].base;
        var rp_pty = registry.types_items[@intCast(usize, rp_pointee)];
        var rp_bounds: u8 = @intCast(u8, 0);
        if ((mode & @intCast(u32, 16)) != @intCast(u32, 0)) { rp_bounds = @intCast(u8, 1); }
        if ((mode & @intCast(u32, 32)) != @intCast(u32, 0) and rp_pty.kind == type_mod.TypeKind.struct_type) {
            var rp_st = registry.st_items[@intCast(usize, rp_pty.payload_idx)];
            if (rp_bounds == @intCast(u8, 0) or @intCast(usize, field_id) < @intCast(usize, rp_st.fields_count)) {
                var rp_r: []const u8 = "->"; bufferedWriterWrite(writer, rp_r);
                var rp_nm = nm_mod.nameManglerMintField(mangler, field_name_id, rp_pointee);
                bufferedWriterWrite(writer, rp_nm);
            }
            return @intCast(u8, 1);
        }
        if ((mode & @intCast(u32, 64)) != @intCast(u32, 0) and (rp_pty.kind == type_mod.TypeKind.union_type or rp_pty.kind == type_mod.TypeKind.packed_union_type)) {
            var rp_up = registry.un_items[@intCast(usize, rp_pty.payload_idx)];
            if (rp_bounds == @intCast(u8, 0) or @intCast(usize, field_id) < @intCast(usize, rp_up.fields_count)) {
                var rp_r: []const u8 = "->"; bufferedWriterWrite(writer, rp_r);
                var rp_nm = nm_mod.nameManglerMintMember(mangler, field_name_id, rp_pointee);
                bufferedWriterWrite(writer, rp_nm);
            }
            return @intCast(u8, 1);
        }
        if ((mode & @intCast(u32, 128)) != @intCast(u32, 0) and rp_pty.kind == type_mod.TypeKind.tuple_type) {
            var rp_tup = registry.tup_items[@intCast(usize, rp_pty.payload_idx)];
            if (rp_bounds == @intCast(u8, 0) or @intCast(usize, field_id) < @intCast(usize, rp_tup.elems_count)) {
                var rp_ar: []const u8 = "->_"; bufferedWriterWrite(writer, rp_ar);
                bfWriteU32(writer, field_id);
            }
            return @intCast(u8, 1);
        }
        if ((mode & @intCast(u32, 256)) != @intCast(u32, 0) and rp_pty.kind == type_mod.TypeKind.tagged_union_type) {
            if (field_id == type_mod.TU_FIELD_TAG) { var rp_tt: []const u8 = "->tag"; bufferedWriterWrite(writer, rp_tt); return @intCast(u8, 1); }
        }
        return @intCast(u8, 0);
    }
    if ((mode & @intCast(u32, 1)) != @intCast(u32, 0) and (rfa_bty.kind == type_mod.TypeKind.struct_type or rfa_bty.kind == type_mod.TypeKind.union_type or rfa_bty.kind == type_mod.TypeKind.packed_union_type)) {
        var vn_fcount: usize = @intCast(usize, 0);
        if (rfa_bty.kind == type_mod.TypeKind.struct_type) {
            var vn_st = registry.st_items[@intCast(usize, rfa_bty.payload_idx)];
            vn_fcount = @intCast(usize, vn_st.fields_count);
        } else {
            var vn_up = registry.un_items[@intCast(usize, rfa_bty.payload_idx)];
            vn_fcount = @intCast(usize, vn_up.fields_count);
        }
        if ((mode & @intCast(u32, 16)) == @intCast(u32, 0) or @intCast(usize, field_id) < vn_fcount) {
            var vn_d: []const u8 = "."; bufferedWriterWrite(writer, vn_d);
            var vn_nm = if (rfa_bty.kind == type_mod.TypeKind.struct_type) nm_mod.nameManglerMintField(mangler, field_name_id, base_ty) else nm_mod.nameManglerMintMember(mangler, field_name_id, base_ty);
            bufferedWriterWrite(writer, vn_nm);
            return @intCast(u8, 1);
        }
        return @intCast(u8, 0);
    }
    if ((mode & @intCast(u32, 2)) != @intCast(u32, 0) and rfa_bty.kind == type_mod.TypeKind.tuple_type) {
        var vt_tup = registry.tup_items[@intCast(usize, rfa_bty.payload_idx)];
        if ((mode & @intCast(u32, 16)) == @intCast(u32, 0) or @intCast(usize, field_id) < @intCast(usize, vt_tup.elems_count)) {
            var vt_d: []const u8 = "._"; bufferedWriterWrite(writer, vt_d);
            bfWriteU32(writer, field_id);
            return @intCast(u8, 1);
        }
        return @intCast(u8, 0);
    }
    return @intCast(u8, 0);
}


 pub const C89Emitter = struct {
     writer: BufferedWriter,
     indent: u32,
     alloc: *Sand,
     persist_alloc: *Sand,
     registry: *TypeRegistry,
     interner: *StringInterner,
     mangler: *NameMangler,
     diag: *DiagnosticCollector,
     switch_cases: *SwitchCaseArrayList,
     call_args: *U32ArrayList,
     current_fn: *LirFunction,
     current_fn_scope: u32,
     spill: *lir_stream_mod.LirStream,
     fn_slots: [*]lir_mod.LirSlot,
     fn_slots_start: usize,
     fn_slots_len: usize,
     spill_arena: *Sand,
    d4_wtype: [*]u32,
    d4_wflag: [*]u8,
    d4_fcar: [*]u32,
    d4_t2p: [*]u32,
    t2pos: [*]u32,
    t2pos_conc: [*]u32,
    t2pos_max: u32,
      d4_dead: [*]u8,
      d4_max_temp: u32,
      d4_local: [*]u8,
      d4_nodecl: [*]u8,
      d4_lread: [*]u8,
       bb_used: [*]u8,
       bb_used_count: u32,
       nest_ok: u8,
       nest_max: u32,
       nest_inl: [*]u8,
     emitted_type_set: U32ToU32Map,
     fwd_decl_set: U32ToU32Map,
      // P4 fix round 2: the completed emission classification (type_resolver
      // `EmissionClassification`, owned by `CompilerContext`; filled at the
      // pre-emit `phase_EmissionClassification` boundary). The emitter READS
      // only — never classifies (Decision-vs-spelling rule).
      classif: *type_resolver.EmissionClassification,
      // P6-pre: the C89 spelling planner state (per-const carrier side tables,
      // filled at the same boundary) + the current fn's plan key (its LIR spill
      // slot offset, set at fn entry in `emitFunctionSet`). The emitter READS
      // carriers at spell time only — never derives them (Decision-vs-spelling:
      // `intConstTypeForValue` is deleted; the derivation lives in `c89_plan`).
      // P12: the same state carries `typedef_order` (the typedef emission
      // order, planned ONCE at the boundary); the emitter walks it and never
      // sorts.
      plan: *c89_plan.C89SpellPlan,
      plan_fn_key: u32,
        // Task 6 (z98-print-formatting): float `{x}` prints a hand-rolled C89
        // hex-float. The helper is compiler-generated static C emitted on
        // demand — adding a function to std_fmt would move the four pinned
        // 4-MD5 dumps (the dump carries the whole reachable module C).
        need_fhex32: u8,
        need_fhex64: u8,
         module_reg: *mr_mod.ModuleRegistry,
       std_fmt_module_id: u32,
       reachable: U32ToU32Map,
      prune_active: u8,
      error_code_registry: *hash_mod.U32ToU32Map,
      dedup_names: [*]u32,
      dedup_cap: u32,
     dedup_count: u32,
      fl_name_ids: [*]u32,
       fl_temps: [*]u32,
        fl_count: u32,
      temp_global_map: U32ToU32Map,
      ts_ref_set: U32ToU32Map,
      // D5-6: persistent dedup maps reused across emitModuleHeaderFile /
      // emitGlobalDecls calls (cleared at entry) instead of a fresh map per
      // module/file. Same keys, same dedup result.
      gd_set: U32ToU32Map,
      gg_set: U32ToU32Map,
      // D5/D10 fix round 2: every extern-definition name across the whole
      // compilation unit (built once from the full fn-slot range before the
      // per-module windows are narrowed; bit 1 of the streamed `is_extern`
      // header marks an extern definition).
      extern_def_set: U32ToU32Map,
      extern_def_set_built: u8,
      global_decls: [*]lir_mod.ModuleGlobalDecl,
      global_decls_len: u32,
      // M2 T1C-F: the shared const-init trees (decl -> root) for rodata defs.
      const_inits: *const_init_eval.ConstInitTable,
      // Task 9 fix round 3 (Q7): stable module-init call order computed by
      // `phase_LIRLowering` (dependency-ordered `__module_init` calls).
      module_init_order: [*]u32,
      module_init_order_len: usize,
      safe_checks: bool,
      // P3-M1 debug map. Null/0 when `--debug` is off: the emit path is
      // byte- and work-identical to the pre-map compiler.
      debug_map: ?*debug_map.DebugMapWriter,
      debug_store: ?*debug_map.DebugSpanStore,
      debug_symbols: ?*debug_map.DebugSymbolList,
      dbg_spans: [*]lir_mod.DebugSpanEntry,
      dbg_spans_len: usize,
      dbg_src_file_id: u32,
      dbg_src_len: u32,
      dbg_fn_span: u32,
   };

pub fn c89EmitterInit(reg: *TypeRegistry, interner: *StringInterner, mangler: *NameMangler, diag: *DiagnosticCollector, sc: *SwitchCaseArrayList, ca: *U32ArrayList, alloc: *Sand, persist_alloc: *Sand, error_code_reg: *hash_mod.U32ToU32Map, classif: *type_resolver.EmissionClassification, plan: *c89_plan.C89SpellPlan, safe_checks: bool) C89Emitter {
    return C89Emitter{
        .writer = bufferedWriterInit(),
        .indent = @intCast(u32, 0),
        .alloc = alloc,
        .persist_alloc = persist_alloc,
        .registry = reg,
        .interner = interner,
        .mangler = mangler,
        .diag = diag,
         .switch_cases = sc,
         .call_args = ca,
         .current_fn = undefined,
         .current_fn_scope = @intCast(u32, 0),
         .spill = undefined,
         .fn_slots = undefined,
         .fn_slots_start = @intCast(usize, 0),
         .fn_slots_len = @intCast(usize, 0),
         .spill_arena = undefined,
         .d4_wtype = undefined,
         .d4_wflag = undefined,
         .d4_fcar = undefined,
         .d4_t2p = undefined,
         .t2pos = undefined,
         .t2pos_conc = undefined,
         .t2pos_max = @intCast(u32, 0),
         .d4_dead = undefined,
         .d4_max_temp = @intCast(u32, 0),
         .d4_local = undefined,
         .d4_nodecl = undefined,
         .d4_lread = undefined,
         .bb_used = undefined,
         .bb_used_count = @intCast(u32, 0),
         .nest_ok = @intCast(u8, 0),
         .nest_max = @intCast(u32, 0),
         .nest_inl = undefined,
         .emitted_type_set = hash_mod.u32ToU32MapInitCap(persist_alloc, reg.types_len),
         .fwd_decl_set = hash_mod.u32ToU32MapInitCap(persist_alloc, reg.types_len),
         // P4 fix round 2: the completed classification state (the emitter
         // READS it; it is filled at the pre-emit `phase_EmissionClassification`
         // boundary, never here).
         .classif = classif,
         .plan = plan,
         .plan_fn_key = @intCast(u32, 0),
         .need_fhex32 = @intCast(u8, 0),
         .need_fhex64 = @intCast(u8, 0),
         .module_reg = undefined,
         .std_fmt_module_id = @intCast(u32, 0xFFFFFFFF),
         .reachable = hash_mod.u32ToU32MapInit(persist_alloc),
         .prune_active = @intCast(u8, 0),
         .error_code_registry = error_code_reg,
          .dedup_names = @ptrCast([*]u32, alloc_mod.sandAlloc(persist_alloc, @intCast(usize, 128) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable),
          .dedup_cap = @intCast(u32, 128),
          .dedup_count = @intCast(u32, 0),
            .fl_name_ids = @ptrCast([*]u32, alloc_mod.sandAlloc(persist_alloc, @intCast(usize, 128) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable),
            .fl_temps = @ptrCast([*]u32, alloc_mod.sandAlloc(persist_alloc, @intCast(usize, 128) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable),
            .fl_count = @intCast(u32, 0),
           .temp_global_map = hash_mod.u32ToU32MapInit(persist_alloc),
           .ts_ref_set = hash_mod.u32ToU32MapInit(persist_alloc),
           .gd_set = hash_mod.u32ToU32MapInit(persist_alloc),
           .gg_set = hash_mod.u32ToU32MapInit(persist_alloc),
           .extern_def_set = hash_mod.u32ToU32MapInit(persist_alloc),
           .extern_def_set_built = @intCast(u8, 0),
           .global_decls = undefined,
           .global_decls_len = @intCast(u32, 0),
           .const_inits = undefined,
           .module_init_order = undefined,
           .module_init_order_len = @intCast(usize, 0),
           .safe_checks = safe_checks,
           .debug_map = null,
           .debug_store = null,
           .debug_symbols = null,
           .dbg_spans = undefined,
           .dbg_spans_len = @intCast(usize, 0),
           .dbg_src_file_id = @intCast(u32, 0),
           .dbg_src_len = @intCast(u32, 0),
           .dbg_fn_span = @intCast(u32, 0),
       };
}

fn aggregateKeyword(kind: TypeKind) []const u8 {
    if (kind == TypeKind.union_type) { var s: []const u8 = "union "; return s; }
    if (kind == TypeKind.packed_union_type) { var s: []const u8 = "union "; return s; }
    var s: []const u8 = "struct "; return s;
}

// P3 (emitter sanitization): the canonical C-type-name derivation lives in
// `type_registry.typeCName` — every kind's spelling (incl. F2's slice-element
// rule and the synthetic `Arr_`/`Tup_`/`Slice_`/`Opt_`/`EU_`/`FS_`/`FP_`/`FN_`/
// `ES_` compositions) is derived there, synthetic names minted once through the
// P1 `name_mangler.zig` authority, and the `c_name_map` memo is owned by the
// derivation. This is a pure consumer wrapper: the emitter performs no
// C-type-name derivation of its own (declaration sites and use sites both
// consume this).
fn getCTypeName(reg: *TypeRegistry, mangler: *NameMangler, tid: u32) []const u8 {
    return type_mod.typeCName(reg, mangler, tid);
}

// P14 (Class B): raw first-match `TempDecl.type_id` read — the search is the
// per-fn `t2pos` map (first-match, built once at the fn's emission entry in
// `emitHoistedDecls`); the filter is unchanged (no UNDEFINED gate; multi-decl
// first-match which-wins kept); miss = 0xFFFFFFFF.
fn getTempTypeByIndex(emitter: *C89Emitter, temp_id: u32) u32 {
    if (temp_id >= emitter.t2pos_max) return @intCast(u32, 0xFFFFFFFF);
    var p = emitter.t2pos[@intCast(usize, temp_id)];
    if (p == @intCast(u32, 0xFFFFFFFF)) return @intCast(u32, 0xFFFFFFFF);
    return emitter.current_fn.hoisted_temps.items[@intCast(usize, p)].type_id;
}

// A2/A: true when a temp's resolved C integer type is 64-bit (i64/u64, a
// 64-bit arbitrary int, or a 64-bit-backed enum). `switch_br` lowers such
// conditions to a C if/else chain because `switch` on a 64-bit controlling
// expression is rejected by OpenWatcom (`E1078`) and is not C89.
fn tempIs64BitInt(emitter: *C89Emitter, temp_id: u32) u8 {
    var tid = getTempTypeByIndex(emitter, temp_id);
    if (tid == @intCast(u32, 0xFFFFFFFF)) return @intCast(u8, 0);
    if (tid == type_mod.TYPE_UNDEFINED or tid == type_mod.TYPE_VOID) return @intCast(u8, 0);
    var kind = emitter.registry.types_items[@intCast(usize, tid)].kind;
    if (kind != type_mod.TypeKind.enum_type and
        type_mod.typeRegistryIsIntKind(emitter.registry, tid) == @intCast(u8, 0)) return @intCast(u8, 0);
    if (type_mod.typeRegistryIntCarrierIs64(emitter.registry, tid)) return @intCast(u8, 1);
    return @intCast(u8, 0);
}

// F1: the switch condition's signedness/width for case-label spelling. Enums
// follow their backing type (via `typeRegistryIntIsSigned`); an untyped integer
// literal and `c_char` count signed, bool and the unsigned kinds do not.
fn switchCondIsSigned(emitter: *C89Emitter, tid: u32) u8 {
    if (tid == @intCast(u32, 0xFFFFFFFF) or tid == type_mod.TYPE_UNDEFINED or tid == type_mod.TYPE_VOID) return @intCast(u8, 0);
    if (@intCast(usize, tid) >= emitter.registry.types_len) return @intCast(u8, 0);
    var k = emitter.registry.types_items[@intCast(usize, tid)].kind;
    if (k == type_mod.TypeKind.enum_type) {
        if (type_mod.typeRegistryIntIsSigned(emitter.registry, tid)) return @intCast(u8, 1);
        return @intCast(u8, 0);
    }
    if (type_mod.typeRegistryIntSignednessClass(emitter.registry, tid) == @intCast(i8, 1)) return @intCast(u8, 1);
    return @intCast(u8, 0);
}

fn switchCondWidthBits(emitter: *C89Emitter, tid: u32) u32 {
    if (tid == @intCast(u32, 0xFFFFFFFF) or tid == type_mod.TYPE_UNDEFINED or tid == type_mod.TYPE_VOID) return @intCast(u32, 32);
    if (@intCast(usize, tid) >= emitter.registry.types_len) return @intCast(u32, 32);
    var k = emitter.registry.types_items[@intCast(usize, tid)].kind;
    if (k == type_mod.TypeKind.integer_literal_type) return @intCast(u32, 32);
    if (k == type_mod.TypeKind.enum_type or type_mod.typeRegistryIsIntKind(emitter.registry, tid) != @intCast(u8, 0)) {
        var w = type_mod.typeRegistryIntWidthBits(emitter.registry, tid);
        if (w == @intCast(u8, 0)) return @intCast(u32, 32);
        return @intCast(u32, w);
    }
    return @intCast(u32, 32);
}

// D1-1: the `first matching hoisted temp with a concrete (non-UNDEFINED) type`
// truth table, returning the type id or TYPE_UNDEFINED (0) when absent. This is
// the exact shape the int-const / addr-of-field / tagged-binop / temp-info
// resolution sites share; the remaining hoisted-temp scans have different
// defaults or last-match semantics and are intentionally not routed here.
// P14 (Class B): the search is the per-fn `t2pos_conc` map read (first match
// with a non-UNDEFINED type id; multi-decl first-concrete which-wins kept).
fn hoistedTypeOfInFn(emitter: *C89Emitter, temp_id: u32) u32 {
    if (temp_id >= emitter.t2pos_max) return @intCast(u32, 0);
    var p = emitter.t2pos_conc[@intCast(usize, temp_id)];
    if (p == @intCast(u32, 0xFFFFFFFF)) return @intCast(u32, 0);
    return emitter.current_fn.hoisted_temps.items[@intCast(usize, p)].type_id;
}

fn hoistedTypeOf(emitter: *C89Emitter, temp_id: u32) u32 {
    return hoistedTypeOfInFn(emitter, temp_id);
}

// D1-1: first matching hoisted temp's type_id (no UNDEFINED filter), or 0 when
// absent. The exact shape the load/store-global id lookups share.
// P14 (Class B): the search is the per-fn `t2pos` map read (raw first-match,
// multi-decl first-match which-wins kept); miss = 0.
fn hoistedTypeId(emitter: *C89Emitter, temp_id: u32) u32 {
    if (temp_id >= emitter.t2pos_max) return @intCast(u32, 0);
    var p = emitter.t2pos[@intCast(usize, temp_id)];
    if (p == @intCast(u32, 0xFFFFFFFF)) return @intCast(u32, 0);
    return emitter.current_fn.hoisted_temps.items[@intCast(usize, p)].type_id;
}


pub fn emitIncludes(writer: *BufferedWriter) void {
    var l0: []const u8 = "#include \"zig_compat.h\"\n";
    bufferedWriterWrite(writer, l0);
    var l1: []const u8 = "#include \"zig_runtime.h\"\n";
    bufferedWriterWrite(writer, l1);
}


// Open DIR/<name> for writing; abort the compile on failure. Returns the fd.
// The path buffer is fixed [512]u8; if dir+name would overflow it, abort with a
// diagnostic rather than silently truncating (mirrors main.zig's module-file
// path-length guard at the output_dir_set emission site).
fn openSupportOutputFile(dir_path: []const u8, name: []const u8) usize {
    if (dir_path.len + @intCast(usize, 1) + name.len + @intCast(usize, 1) > @intCast(usize, 511)) {
        var lmsg: []const u8 = "error: output filename too long\n";
        pal.stderr_write(lmsg);
        pal.exit(@intCast(u8, 1));
    }
    var path: [512]u8 = undefined;
    var p: usize = @intCast(usize, 0);
    var i: usize = @intCast(usize, 0);
    while (i < dir_path.len and p < @intCast(usize, 510)) : (i += @intCast(usize, 1)) {
        path[p] = dir_path[i];
        p += 1;
    }
    path[p] = @intCast(u8, '/');
    p += 1;
    var j: usize = @intCast(usize, 0);
    while (j < name.len and p < @intCast(usize, 511)) : (j += @intCast(usize, 1)) {
        path[p] = name[j];
        p += 1;
    }
    var fd: usize = pal.fileOpen(path[0..p], @intCast(i32, 0));
    if (fd == pal.INVALID_FD) {
        var emsg: []const u8 = "error: cannot open output file\n";
        pal.stderr_write(emsg);
        pal.exit(@intCast(u8, 1));
    }
    return fd;
}

// Write the canonical support files (headers + runtime sources) into DIR so the
// emitted tree builds with `-I .` and every emitted `.c`, independent of where
// the compiler lives. Byte content lives in emit_support.zig; the .sh gate
// scripts/check_emit_support.sh asserts emitted == canonical.
pub fn emitSupportFiles(emitter: *C89Emitter, dir_path: []const u8) void {
    var fd0: usize = openSupportOutputFile(dir_path, "zig_compat.h");
    var w0: BufferedWriter = bufferedWriterInitFd(fd0);
    emit_support.emitZigCompatHSupport(&w0);
    bufferedWriterFlush(&w0);
    pal.fileClose(fd0);

    var fd1: usize = openSupportOutputFile(dir_path, "zig_runtime.h");
    var w1: BufferedWriter = bufferedWriterInitFd(fd1);
    emit_support.emitZigRuntimeHSupport(&w1, emitter.safe_checks);
    bufferedWriterFlush(&w1);
    pal.fileClose(fd1);

    // net_prelude.h is only needed by a program that reaches std_net (the sole
    // module carrying the `<net_prelude.h>` c-include). Emit it conditionally:
    // self-contained output still means everything the program needs is present,
    // and a stdio-only program legitimately needs no net prelude.
    if (scriptNetEmitted(emitter) != @intCast(u8, 0)) {
        var fd2: usize = openSupportOutputFile(dir_path, "net_prelude.h");
        var w2: BufferedWriter = bufferedWriterInitFd(fd2);
        emit_support.emitNetPreludeHSupport(&w2);
        bufferedWriterFlush(&w2);
        pal.fileClose(fd2);
    }

    // std_os_prelude.h is emitted only when std_os is reachable (the module
    // carrying the `<std_os_prelude.h>` c-include). Same conditional rule as
    // net_prelude.h: self-contained output means present iff referenced.
    if (scriptStdOsEmitted(emitter) != @intCast(u8, 0)) {
        var fd6: usize = openSupportOutputFile(dir_path, "std_os_prelude.h");
        var w6: BufferedWriter = bufferedWriterInitFd(fd6);
        emit_support.emitStdOsPreludeHSupport(&w6);
        bufferedWriterFlush(&w6);
        pal.fileClose(fd6);
    }

    // std_time_prelude.h is emitted only when std_time is reachable (the module
    // carrying the `<std_time_prelude.h>` c-include). Same conditional rule as
    // net_prelude.h / std_os_prelude.h: self-contained output means present iff
    // referenced.
    if (scriptStdTimeEmitted(emitter) != @intCast(u8, 0)) {
        var fd7: usize = openSupportOutputFile(dir_path, "std_time_prelude.h");
        var w7: BufferedWriter = bufferedWriterInitFd(fd7);
        emit_support.emitStdTimePreludeHSupport(&w7);
        bufferedWriterFlush(&w7);
        pal.fileClose(fd7);
    }

    // std_page_prelude.h is emitted only when std_page is reachable (the module
    // carrying the `<std_page_prelude.h>` c-include). Same conditional rule as
    // net_prelude.h / std_os_prelude.h / std_time_prelude.h: self-contained
    // output means present iff referenced (the D3 value-ref closure).
    if (scriptStdPageEmitted(emitter) != @intCast(u8, 0)) {
        var fd8: usize = openSupportOutputFile(dir_path, "std_page_prelude.h");
        var w8: BufferedWriter = bufferedWriterInitFd(fd8);
        emit_support.emitStdPagePreludeHSupport(&w8);
        bufferedWriterFlush(&w8);
        pal.fileClose(fd8);
    }

    var fd3: usize = openSupportOutputFile(dir_path, "zig_runtime.c");
    var w3: BufferedWriter = bufferedWriterInitFd(fd3);
    emit_support.emitZigRuntimeCSupport(&w3, emitter.safe_checks);
    bufferedWriterFlush(&w3);
    pal.fileClose(fd3);

    var fd4: usize = openSupportOutputFile(dir_path, "zig_pal.c");
    var w4: BufferedWriter = bufferedWriterInitFd(fd4);
    emit_support.emitZigPalCSupport(&w4);
    bufferedWriterFlush(&w4);
    pal.fileClose(fd4);

    var fd5: usize = openSupportOutputFile(dir_path, "c_exit.c");
    var w5: BufferedWriter = bufferedWriterInitFd(fd5);
    emit_support.emitCExitCSupport(&w5);
    bufferedWriterFlush(&w5);
    pal.fileClose(fd5);

    var fd8: usize = openSupportOutputFile(dir_path, "zig_nocrt.c");
    var w8: BufferedWriter = bufferedWriterInitFd(fd8);
    emit_support.emitZigNocrtCSupport(&w8);
    bufferedWriterFlush(&w8);
    pal.fileClose(fd8);
}


// P12: the typedef emission order (and the P2 popped/append cycle-residue
// derivation) is planned at the pre-emit `phase_EmissionClassification`
// boundary — `c89_plan.tstTopologicalSort` / `c89_plan.spellPlanPlanTypeOrder`;
// the emitter walks the carried `c89_plan.C89SpellPlan.typedef_order` and
// never sorts (Decision-vs-spelling).

fn ctypeGuardWrite(writer: *BufferedWriter, kind: TypeKind) void {
    if (kind == TypeKind.struct_type or kind == TypeKind.tagged_union_type) {
        var tag: []const u8 = "ZIG_STRUCT_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.union_type or kind == TypeKind.packed_union_type) {
        var tag: []const u8 = "ZIG_UNION_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.enum_type) {
        var tag: []const u8 = "ZIG_ENUM_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.error_set_type) {
        var tag: []const u8 = "ZIG_ERROR_SET_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.slice_type) {
        var tag: []const u8 = "ZIG_SLICE_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.optional_type) {
        var tag: []const u8 = "ZIG_OPTIONAL_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.error_union_type) {
        var tag: []const u8 = "ZIG_ERRORUNION_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.array_type) {
        var tag: []const u8 = "ZIG_ARRAY_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.tuple_type) {
        var tag: []const u8 = "ZIG_TUPLE_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.fn_type) {
        var tag: []const u8 = "ZIG_FNPTR_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.i64_type) {
        var tag: []const u8 = "ZIG_I64_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.u64_type) {
        var tag: []const u8 = "ZIG_U64_"; bufferedWriterWrite(writer, tag);
    } else if (kind == TypeKind.f64_type) {
        var tag: []const u8 = "ZIG_F64_"; bufferedWriterWrite(writer, tag);
    } else {
        var tag: []const u8 = "ZIG_TYPE_"; bufferedWriterWrite(writer, tag);
    }
}

fn guardMacroCNameWrite(writer: *BufferedWriter, cname: []const u8) void {
    var i: usize = @intCast(usize, 0);
    while (i < cname.len) : (i += @intCast(usize, 1)) {
        var c: u8 = cname[i];
        var is_id_ch: bool = (c >= @intCast(u8, 'a') and c <= @intCast(u8, 'z')) or
            (c >= @intCast(u8, 'A') and c <= @intCast(u8, 'Z')) or
            (c >= @intCast(u8, '0') and c <= @intCast(u8, '9')) or
            (c == @intCast(u8, '_'));
        if (is_id_ch) {
            bufferedWriterWriteByte(writer, c);
        } else {
            bufferedWriterWriteByte(writer, @intCast(u8, '_'));
        }
    }
}

// D5-4: the FNV-31-style dedup key over an emitted C name, shared by the four
// dedup sites (emitTypeDefOnce, the shared-header and single-file forward-typedef
// loops, and emitModuleHeaderFile).
fn cnameDedupKey(cname: []const u8) u32 {
    var dedup_key: u32 = @intCast(u32, 0);
    var h_ci: usize = @intCast(usize, 0);
    while (h_ci < cname.len) : (h_ci += @intCast(usize, 1)) {
        dedup_key = dedup_key *% @intCast(u32, 31) +% @intCast(u32, cname[h_ci]);
    }
    return dedup_key;
}

// Task 6 (z98-print-formatting): emit a type definition once, deduped by the
// emitted C name. `gated` selects the `#ifndef ZIG_*_<cname>` guard form (the
// shared-header sub-passes) vs the bare form (the single-file sub-passes).
// Extracted so the fn dependency emission below reuses exactly the same
// text/dedup as the type loops.
fn emitTypeDefOnce(emitter: *C89Emitter, tid: u32, seen: *U32ToU32Map, gated: u8) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var cname = getCTypeName(reg, emitter.mangler, tid);
    var dedup_key = cnameDedupKey(cname);
    if (hash_mod.u32ToU32MapGet(seen, dedup_key) != null) return;
    hash_mod.u32ToU32MapPut(seen, dedup_key, @intCast(u32, 1));
    emitDefDeps(emitter, tid, seen, gated);
    if (gated == @intCast(u8, 0)) {
        emitTypeDefinition(emitter, tid);
        return;
    }
    var g0: []const u8 = "#ifndef "; bufferedWriterWrite(&emitter.writer, g0);
    ctypeGuardWrite(&emitter.writer, ty.kind);
    guardMacroCNameWrite(&emitter.writer, cname);
    var g1: []const u8 = "\n#define "; bufferedWriterWrite(&emitter.writer, g1);
    ctypeGuardWrite(&emitter.writer, ty.kind);
    guardMacroCNameWrite(&emitter.writer, cname);
    var g2: []const u8 = "\n"; bufferedWriterWrite(&emitter.writer, g2);
    emitTypeDefinition(emitter, tid);
    var g3: []const u8 = "#endif /* "; bufferedWriterWrite(&emitter.writer, g3);
    ctypeGuardWrite(&emitter.writer, ty.kind);
    bufferedWriterWrite(&emitter.writer, cname);
    var g4: []const u8 = " */\n"; bufferedWriterWrite(&emitter.writer, g4);
}

// Task 6: the topological sort's edges cover value-embedding types, but a
// pointer member's C type is its POINTEE's C type (`*enum` -> `E*`, `*fn` ->
// the fn-pointer typedef, `*?T` -> `Opt*`, `*[]T` -> `Slice*`), and a pointer
// is not an emit edge. So a type whose C definition names such a typedef can be
// emitted before it (gcc: unknown type name). Emit the referenced typedefs
// first at the type's own emission site (dedup via `seen`; a program whose
// ordering already worked is untouched because the typedef is already emitted).
fn emitPointeeDep(emitter: *C89Emitter, ptid: u32, seen: *U32ToU32Map, gated: u8, depth: u32) void {
    // Task 8 (B3): one documented pointer-chain depth cap (16), aligned with
    // the validator (`lower.zig printFmtPointeeNameOk`/`printFmtAggFieldsOk`),
    // `zigPrintNameAppend` and the type resolver. The old cap (8) truncated
    // this dependency walk below the validator's acceptance, so a >9-deep
    // chain emitted C that referenced an unemitted wrapper typedef (gcc
    // `unknown type name`). Beyond 16 the validator clean-rejects error[3063].
    if (depth > 16) return;
    if (@intCast(usize, ptid) >= emitter.registry.types_len) return;
    var pk = emitter.registry.types_items[@intCast(usize, ptid)].kind;
    if (pk == TypeKind.ptr_type or pk == TypeKind.many_ptr_type) {
        var base = emitter.registry.ptr_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, ptid)].payload_idx)].base;
        emitPointeeDep(emitter, base, seen, gated, depth + @intCast(u32, 1));
        return;
    }
    if (pk == TypeKind.optional_type) {
        var op = emitter.registry.opt_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, ptid)].payload_idx)];
        emitPointeeDep(emitter, op.payload, seen, gated, depth + @intCast(u32, 1));
        emitTypeDefOnce(emitter, ptid, seen, gated);
        return;
    }
    if (pk == TypeKind.slice_type) {
        var sp = emitter.registry.slice_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, ptid)].payload_idx)];
        emitPointeeDep(emitter, sp.elem, seen, gated, depth + @intCast(u32, 1));
        emitTypeDefOnce(emitter, ptid, seen, gated);
        return;
    }
    if (pk == TypeKind.array_type) {
        var ap = emitter.registry.array_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, ptid)].payload_idx)];
        emitPointeeDep(emitter, ap.elem, seen, gated, depth + @intCast(u32, 1));
        emitTypeDefOnce(emitter, ptid, seen, gated);
        return;
    }
    if (pk == TypeKind.error_union_type) {
        var ep = emitter.registry.eu_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, ptid)].payload_idx)];
        emitPointeeDep(emitter, ep.payload, seen, gated, depth + @intCast(u32, 1));
        emitTypeDefOnce(emitter, ptid, seen, gated);
        return;
    }
    // A typedef with no forward declaration: fn-pointer, enum, error set,
    // i64/u64/f64 carrier, and packed struct/packed union (the shared-header
    // forward pass deliberately skips packed aggregates). `struct`/`union`/
    // `tagged union` get a forward typedef in the shared header, and scalars
    // have no definition.
    if (pk == TypeKind.fn_type or pk == TypeKind.enum_type or pk == TypeKind.error_set_type or pk == TypeKind.i64_type or pk == TypeKind.u64_type or pk == TypeKind.f64_type or pk == TypeKind.packed_union_type) {
        emitTypeDefOnce(emitter, ptid, seen, gated);
        return;
    }
    if (pk == TypeKind.struct_type and type_mod.typeRegistryIsPacked(emitter.registry, ptid)) {
        emitTypeDefOnce(emitter, ptid, seen, gated);
    }
}

fn emitDepMember(emitter: *C89Emitter, mtid: u32, seen: *U32ToU32Map, gated: u8) void {
    if (@intCast(usize, mtid) >= emitter.registry.types_len) return;
    var mk = emitter.registry.types_items[@intCast(usize, mtid)].kind;
    if (mk == TypeKind.fn_type) {
        emitTypeDefOnce(emitter, mtid, seen, gated);
        return;
    }
    if (mk == TypeKind.ptr_type or mk == TypeKind.many_ptr_type) {
        var base = emitter.registry.ptr_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, mtid)].payload_idx)].base;
        emitPointeeDep(emitter, base, seen, gated, @intCast(u32, 0));
    }
}

fn emitTypeDeps(emitter: *C89Emitter, tid: u32, seen: *U32ToU32Map, gated: u8) void {
    if (@intCast(usize, tid) >= emitter.registry.types_len) return;
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    if (ty.kind == TypeKind.struct_type) {
        var sp = emitter.registry.st_items[@intCast(usize, ty.payload_idx)];
        var i: usize = @intCast(usize, 0);
        while (i < @intCast(usize, sp.fields_count)) : (i += @intCast(usize, 1)) {
            emitDepMember(emitter, emitter.registry.fe_items[@intCast(usize, sp.fields_start) + i].type_id, seen, gated);
        }
    } else if (ty.kind == TypeKind.union_type) {
        var up = emitter.registry.un_items[@intCast(usize, ty.payload_idx)];
        var i: usize = @intCast(usize, 0);
        while (i < @intCast(usize, up.fields_count)) : (i += @intCast(usize, 1)) {
            emitDepMember(emitter, emitter.registry.fe_items[@intCast(usize, up.fields_start) + i].type_id, seen, gated);
        }
    } else if (ty.kind == TypeKind.tagged_union_type) {
        var tp = emitter.registry.tu_items[@intCast(usize, ty.payload_idx)];
        var i: usize = @intCast(usize, 0);
        while (i < @intCast(usize, tp.fields_count)) : (i += @intCast(usize, 1)) {
            emitDepMember(emitter, emitter.registry.fe_items[@intCast(usize, tp.fields_start) + i].type_id, seen, gated);
        }
    } else if (ty.kind == TypeKind.tuple_type) {
        var tup = emitter.registry.tup_items[@intCast(usize, ty.payload_idx)];
        var i: usize = @intCast(usize, 0);
        while (i < @intCast(usize, tup.elems_count)) : (i += @intCast(usize, 1)) {
            emitDepMember(emitter, emitter.registry.xt_items[@intCast(usize, tup.elems_start) + i], seen, gated);
        }
    } else if (ty.kind == TypeKind.array_type) {
        var elem = emitter.registry.array_items[@intCast(usize, ty.payload_idx)].elem;
        emitDepMember(emitter, elem, seen, gated);
    }
}

// D1 (T2 — composite typedef ordering): the kinds `emitTypeDefinition` writes
// a typedef for. A reference to any other kind (scalars, void, pointers)
// spells no typedef name and must not pull one (the gated form would wrap an
// empty block and move bytes on already-valid output).
fn kindWritesTypedef(kind: TypeKind) bool {
    if (kind == TypeKind.slice_type) return true;
    if (kind == TypeKind.optional_type) return true;
    if (kind == TypeKind.error_union_type) return true;
    if (kind == TypeKind.error_set_type) return true;
    if (kind == TypeKind.tagged_union_type) return true;
    if (kind == TypeKind.enum_type) return true;
    if (kind == TypeKind.struct_type) return true;
    if (kind == TypeKind.union_type) return true;
    if (kind == TypeKind.packed_union_type) return true;
    if (kind == TypeKind.array_type) return true;
    if (kind == TypeKind.tuple_type) return true;
    if (kind == TypeKind.i64_type) return true;
    if (kind == TypeKind.u64_type) return true;
    if (kind == TypeKind.f64_type) return true;
    if (kind == TypeKind.fn_type) return true;
    return false;
}

// D1 (T2): the definition closure of one BY-VALUE reference — the reference's
// own typedef must precede the referrer's definition (`typedef struct {
// Payload value; ... }` embeds Payload; `typedef Elem Name[N];` embeds Elem).
// A pointer reference is complete as a pointer: only its chain-leaf NAME is
// spelled (`Opt*`), and `emitPointeeDep` covers that (a forward typedef
// suffices for named aggregates there).
fn emitDepRef(emitter: *C89Emitter, tid: u32, seen: *U32ToU32Map, gated: u8, depth: u32) void {
    if (depth > 16) return;
    if (@intCast(usize, tid) >= emitter.registry.types_len) return;
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    if (ty.kind == TypeKind.ptr_type or ty.kind == TypeKind.many_ptr_type) {
        var base = emitter.registry.ptr_items[@intCast(usize, ty.payload_idx)].base;
        emitPointeeDep(emitter, base, seen, gated, depth + @intCast(u32, 1));
        return;
    }
    if (!kindWritesTypedef(ty.kind)) return;
    emitTypeDefOnce(emitter, tid, seen, gated);
}

// D1 (T2): the spelling-dependency walk `emitTypeDefOnce` runs before writing
// the definition. Every C name the definition spells must be visible first —
// the Task-6 `emitPointeeDep` site-patch extended to the fn-pointer typedef
// (`typedef RET (*NAME)(PARAMS);` spells its return/param names — the D1
// shape: a fn-pointer typedef naming a `?T`/`E!T` composite typedef) and the
// slice typedef (`typedef struct { Elem* ptr; ... }` spells its elem name),
// plus the by-value completeness closure a pulled composite brings with it
// (`?T`/`E!T`/`[N]T`/tuple embed their payload/elem). The typedef ordering
// relation (`type_registry.typeRefs`) already carries these edges; the
// emission sub-pass split (pointer-only pass before value-embedding pass) can
// still emit a referrer first, so the refs are re-ensured at the referrer's
// own emission site — `seen` dedup makes every pull a no-op wherever the
// order already held (a gcc-valid output has every spelled typedef already
// emitted before its referrer).
fn emitDefDeps(emitter: *C89Emitter, tid: u32, seen: *U32ToU32Map, gated: u8) void {
    if (@intCast(usize, tid) >= emitter.registry.types_len) return;
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    if (ty.kind == TypeKind.fn_type) {
        if ((ty.flags & @intCast(u8, 1)) == @intCast(u8, 0)) return;
        var fp = reg.fn_items[@intCast(usize, ty.payload_idx)];
        emitPointeeDep(emitter, fp.return_type, seen, gated, @intCast(u32, 0));
        var fpend: usize = @intCast(usize, fp.params_start) + @intCast(usize, fp.params_count);
        if (fpend <= reg.xt_len) {
            var pi: usize = @intCast(usize, fp.params_start);
            while (pi < fpend) : (pi += @intCast(usize, 1)) {
                emitPointeeDep(emitter, reg.xt_items[pi], seen, gated, @intCast(u32, 0));
            }
        }
        return;
    }
    if (ty.kind == TypeKind.slice_type) {
        var se = reg.slice_items[@intCast(usize, ty.payload_idx)].elem;
        emitPointeeDep(emitter, se, seen, gated, @intCast(u32, 0));
        return;
    }
    if (ty.kind == TypeKind.optional_type) {
        var op = reg.opt_items[@intCast(usize, ty.payload_idx)];
        emitDepRef(emitter, op.payload, seen, gated, @intCast(u32, 0));
        return;
    }
    if (ty.kind == TypeKind.error_union_type) {
        var ep = reg.eu_items[@intCast(usize, ty.payload_idx)];
        emitDepRef(emitter, ep.payload, seen, gated, @intCast(u32, 0));
        return;
    }
    if (ty.kind == TypeKind.array_type) {
        var ap = reg.array_items[@intCast(usize, ty.payload_idx)];
        emitDepRef(emitter, ap.elem, seen, gated, @intCast(u32, 0));
        return;
    }
    if (ty.kind == TypeKind.tuple_type) {
        var tp = reg.tup_items[@intCast(usize, ty.payload_idx)];
        var ti2: usize = @intCast(usize, 0);
        while (ti2 < @intCast(usize, tp.elems_count)) : (ti2 += @intCast(usize, 1)) {
            emitDepRef(emitter, reg.xt_items[@intCast(usize, tp.elems_start) + ti2], seen, gated, @intCast(u32, 0));
        }
        return;
    }
    if (ty.kind == TypeKind.struct_type or ty.kind == TypeKind.union_type or ty.kind == TypeKind.packed_union_type) {
        if (ty.kind == TypeKind.packed_union_type) return;
        if (ty.kind == TypeKind.struct_type and type_mod.typeRegistryIsPacked(reg, tid)) return;
        var fstart: u32 = @intCast(u32, 0);
        var fcount: u16 = @intCast(u16, 0);
        if (ty.kind == TypeKind.struct_type) {
            var sp = reg.st_items[@intCast(usize, ty.payload_idx)];
            fstart = sp.fields_start; fcount = sp.fields_count;
        } else {
            var up = reg.un_items[@intCast(usize, ty.payload_idx)];
            fstart = up.fields_start; fcount = up.fields_count;
        }
        var fi2: usize = @intCast(usize, 0);
        while (fi2 < @intCast(usize, fcount)) : (fi2 += @intCast(usize, 1)) {
            emitDepRef(emitter, reg.fe_items[@intCast(usize, fstart) + fi2].type_id, seen, gated, @intCast(u32, 0));
        }
        return;
    }
    if (ty.kind == TypeKind.tagged_union_type) {
        var tp = reg.tu_items[@intCast(usize, ty.payload_idx)];
        emitDepRef(emitter, tp.tag_type, seen, gated, @intCast(u32, 0));
        var fi2: usize = @intCast(usize, 0);
        while (fi2 < @intCast(usize, tp.fields_count)) : (fi2 += @intCast(usize, 1)) {
            emitDepRef(emitter, reg.fe_items[@intCast(usize, tp.fields_start) + fi2].type_id, seen, gated, @intCast(u32, 0));
        }
        return;
    }
    if (ty.kind == TypeKind.enum_type) {
        var ep = reg.en_items[@intCast(usize, ty.payload_idx)];
        emitDepRef(emitter, ep.backing_type, seen, gated, @intCast(u32, 0));
        return;
    }
}

// D3-5: the three emission sub-passes shared by `emitSharedHeader`
// (`use_emitted_set`=0: local fwd/emit dedup maps, shared-set membership
// filter, no D2 marker, gated #ifndef guards) and `emitSpecialTypes`
// (`use_emitted_set`=1: persistent emitter maps, no shared filter, D2 measure
// marker, gated=0). Emission order is `sorted` — the P12 carried typedef
// order (planned ONCE at the `phase_EmissionClassification` boundary into
// `c89_plan.C89SpellPlan.typedef_order`; the emitter walks it and never
// sorts). P4: the emit-vs-skip decision
// is the resolver classification's `needs_def_map` group (the former
// `shouldSkipTypeEmission` is deleted); `skip_arb` is gone with it (its arb
// arm was unreachable-equivalent — see `classificationNeedsDef`).
fn emitTypePasses(emitter: *C89Emitter, reg: *TypeRegistry, sorted: [*]u32, gated: u8, use_emitted_set: u8) void {
    var lfwd: hash_mod.U32ToU32Map = undefined;
    var lemit: hash_mod.U32ToU32Map = undefined;
    var fwd_ptr: *U32ToU32Map = &lfwd;
    var emit_ptr: *U32ToU32Map = &lemit;
    var require_shared: u8 = @intCast(u8, 1);
    var d2_marker: u8 = @intCast(u8, 0);
    if (use_emitted_set != @intCast(u8, 0)) {
        fwd_ptr = &emitter.fwd_decl_set;
        emit_ptr = &emitter.emitted_type_set;
        require_shared = @intCast(u8, 0);
        d2_marker = @intCast(u8, 1);
    } else {
        lfwd = hash_mod.u32ToU32MapInitCap(emitter.alloc, reg.types_len);
        lemit = hash_mod.u32ToU32MapInitCap(emitter.alloc, reg.types_len);
    }

    // Pass 1: forward typedefs for named aggregates.
    var tsi: usize = @intCast(usize, 0);
    while (tsi < emitter.plan.typedef_order_len) : (tsi += 1) {
        var tid = sorted[tsi];
        var ty = reg.types_items[@intCast(usize, tid)];
        if (ty.kind == TypeKind.struct_type or ty.kind == TypeKind.tagged_union_type or ty.kind == TypeKind.union_type or ty.kind == TypeKind.packed_union_type) {
            if (ty.name_id != @intCast(u32, 0)) {
                if (ty.kind == TypeKind.struct_type and type_mod.typeRegistryIsPacked(reg, tid)) continue;
                if (ty.kind == TypeKind.packed_union_type) continue;
                var cname = getCTypeName(reg, emitter.mangler, tid);
                var dedup_key = cnameDedupKey(cname);
                if (hash_mod.u32ToU32MapGet(fwd_ptr, dedup_key) == null) {
                    var pre_s: []const u8 = "typedef "; bufferedWriterWrite(&emitter.writer, pre_s);
                    var pre_kw = aggregateKeyword(ty.kind); bufferedWriterWrite(&emitter.writer, pre_kw);
                    bufferedWriterWrite(&emitter.writer, cname);
                    var pre_s2: []const u8 = " "; bufferedWriterWrite(&emitter.writer, pre_s2);
                    bufferedWriterWrite(&emitter.writer, cname);
                    var pre_s3: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, pre_s3);
                    hash_mod.u32ToU32MapPut(fwd_ptr, dedup_key, @intCast(u32, 1));
                }
            }
        }
    }

    // Sub-pass 2a: pointer-only types.
    tsi = @intCast(usize, 0);
    while (tsi < emitter.plan.typedef_order_len) : (tsi += 1) {
        var tid = sorted[tsi];
        if (hash_mod.u32ToU32MapGet(&emitter.classif.pointer_only_map, tid) == null) continue;
        if (require_shared != @intCast(u8, 0)) {
            if (hash_mod.u32ToU32MapGet(&emitter.classif.shared_set, tid) == null) continue;
        }
        if (hash_mod.u32ToU32MapGet(&emitter.classif.needs_def_map, tid) == null) continue;
        emitTypeDeps(emitter, tid, emit_ptr, gated);
        emitTypeDefOnce(emitter, tid, emit_ptr, gated);
    }

    // Sub-pass 2b: value-embedding types.
    tsi = @intCast(usize, 0);
    while (tsi < emitter.plan.typedef_order_len) : (tsi += 1) {
        var tid = sorted[tsi];
        emitNeededTupleAt(emitter, tid, emit_ptr);
        if (hash_mod.u32ToU32MapGet(&emitter.classif.pointer_only_map, tid) != null) continue;
        var ty = reg.types_items[@intCast(usize, tid)];
        if (d2_marker != @intCast(u8, 0)) {
            if (ty.kind == TypeKind.tagged_union_type) {
                var d2m: []const u8 = "D2:t"; pal.measureMarkerWrite(d2m);
                var d2b: [20]u8 = undefined; var d2l = itoa_mod.itoa(tid, d2b[0..]); var d2s: usize = @intCast(usize, 19) - @intCast(usize, d2l); pal.measureMarkerWrite(d2b[d2s..@intCast(usize, 19)]);
                var d2nn: []const u8 = "n"; pal.measureMarkerWrite(d2nn);
                var d2nb: [20]u8 = undefined; var d2nl = itoa_mod.itoa(ty.name_id, d2nb[0..]); var d2ns: usize = @intCast(usize, 19) - @intCast(usize, d2nl); pal.measureMarkerWrite(d2nb[d2ns..@intCast(usize, 19)]);
                var d2mm: []const u8 = "m"; pal.measureMarkerWriteInt(d2mm, ty.module_id);
            }
        }
        if (hash_mod.u32ToU32MapGet(&emitter.classif.needs_def_map, tid) == null) continue;
        emitTypeDeps(emitter, tid, emit_ptr, gated);
        emitTypeDefOnce(emitter, tid, emit_ptr, gated);
    }
    emitNeededTupleTypes(emitter, emit_ptr);
}

pub fn emitSharedHeader(emitter: *C89Emitter, reg: *TypeRegistry, sorted: [*]u32) void {
    // Fix round 2: still scanning the full fn-slot range here (before the
    // per-module windows narrow), so precompute the extern-definition set now.
    ensureExternDefinitionSet(emitter);
    var fg0: []const u8 = "#ifndef ZIG_SPECIAL_TYPES_H\n";
    bufferedWriterWrite(&emitter.writer, fg0);
    var fg1: []const u8 = "#define ZIG_SPECIAL_TYPES_H\n";
    bufferedWriterWrite(&emitter.writer, fg1);
    var fg2: []const u8 = "\n";
    bufferedWriterWrite(&emitter.writer, fg2);
    var pg0: []const u8 = "#include \"zig_compat.h\"\n";
    bufferedWriterWrite(&emitter.writer, pg0);
    var pg1: []const u8 = "#include \"zig_runtime.h\"\n";
    bufferedWriterWrite(&emitter.writer, pg1);
    var pg2: []const u8 = "\n";
    bufferedWriterWrite(&emitter.writer, pg2);
    emitErrorCodePrologue(emitter);
    emitTypePasses(emitter, reg, sorted, @intCast(u8, 1), @intCast(u8, 0));
    var eg0: []const u8 = "#endif /* ZIG_SPECIAL_TYPES_H */\n";
    bufferedWriterWrite(&emitter.writer, eg0);
}

pub fn emitSpecialTypes(emitter: *C89Emitter, reg: *TypeRegistry, sorted: [*]u32) void {
    emitTypePasses(emitter, reg, sorted, @intCast(u8, 0), @intCast(u8, 1));
}

// D3-11: `#define <a><b><c> <value>\n`. `emitDefineMacro` uses u32 itoa and
// `emitDefineMacroWide` uses itoa64 (enum members). The three name parts keep
// every caller's prefix/separator encoding byte-identical without a temp
// buffer.
fn emitDefineMacro(emitter: *C89Emitter, a: []const u8, b: []const u8, c: []const u8, value: u32) void {
    var d0: []const u8 = "#define ";
    bufferedWriterWrite(&emitter.writer, d0);
    bufferedWriterWrite(&emitter.writer, a);
    bufferedWriterWrite(&emitter.writer, b);
    bufferedWriterWrite(&emitter.writer, c);
    var d1: []const u8 = " ";
    bufferedWriterWrite(&emitter.writer, d1);
    var vb: [16]u8 = undefined;
    var vl = itoa_mod.itoa(value, vb[0..]);
    var vs: usize = @intCast(usize, 16) - @intCast(usize, 1) - @intCast(usize, vl);
    bufferedWriterWrite(&emitter.writer, vb[vs..@intCast(usize, 16) - @intCast(usize, 1)]);
    var d2: []const u8 = "\n";
    bufferedWriterWrite(&emitter.writer, d2);
}

fn intConstLitNeedsU64Macro(value: u64) bool {
    return value > @intCast(u64, 4294967295);
}

fn intConstLitNeedsUSuffix(value: u64) bool {
    return value > @intCast(u64, 2147483647);
}

fn intConstLitNegNeedsI64Macro(magnitude: u64) bool {
    return magnitude > @intCast(u64, 2147483647);
}

fn writeIntConstLiteralUntyped(emitter: *C89Emitter, value: u64, negative: bool) void {
    var ib: [24]u8 = undefined;
    var il = itoa_mod.itoa64(value, ib[0..]);
    var is_start: usize = @intCast(usize, @intCast(u32, 23) - il);
    var is_end: usize = @intCast(usize, 23);
    if (negative) {
        var wide = intConstLitNegNeedsI64Macro(value);
        if (wide) {
            var wp: []const u8 = "(-Z98_I64_C(";
            bufferedWriterWrite(&emitter.writer, wp);
        } else {
            var minus: []const u8 = "-";
            bufferedWriterWrite(&emitter.writer, minus);
        }
        bufferedWriterWrite(&emitter.writer, ib[is_start..is_end]);
        if (wide) {
            var wc: []const u8 = "))";
            bufferedWriterWrite(&emitter.writer, wc);
        }
        return;
    }
    var wide_uns = intConstLitNeedsU64Macro(value);
    if (wide_uns) {
        var wp: []const u8 = "Z98_U64_C(";
        bufferedWriterWrite(&emitter.writer, wp);
    }
    bufferedWriterWrite(&emitter.writer, ib[is_start..is_end]);
    if (wide_uns) {
        var wc: []const u8 = ")";
        bufferedWriterWrite(&emitter.writer, wc);
    } else if (intConstLitNeedsUSuffix(value)) {
        var usuf: []const u8 = "u";
        bufferedWriterWrite(&emitter.writer, usuf);
    }
}

fn emitDefineMacroWide(emitter: *C89Emitter, a: []const u8, b: []const u8, c: []const u8, value: u64) void {
    var d0: []const u8 = "#define ";
    bufferedWriterWrite(&emitter.writer, d0);
    bufferedWriterWrite(&emitter.writer, a);
    bufferedWriterWrite(&emitter.writer, b);
    bufferedWriterWrite(&emitter.writer, c);
    var d1: []const u8 = " ";
    bufferedWriterWrite(&emitter.writer, d1);
    writeIntConstLiteralUntyped(emitter, value, false);
    var d2: []const u8 = "\n";
    bufferedWriterWrite(&emitter.writer, d2);
}

// F2: a negative discriminant on a signed enum backing. `magnitude` is the
// absolute value, already computed in i64 space by the caller.
fn emitDefineMacroWideNeg(emitter: *C89Emitter, a: []const u8, b: []const u8, c: []const u8, magnitude: u64) void {
    var d0: []const u8 = "#define ";
    bufferedWriterWrite(&emitter.writer, d0);
    bufferedWriterWrite(&emitter.writer, a);
    bufferedWriterWrite(&emitter.writer, b);
    bufferedWriterWrite(&emitter.writer, c);
    var d1: []const u8 = " ";
    bufferedWriterWrite(&emitter.writer, d1);
    writeIntConstLiteralUntyped(emitter, magnitude, true);
    var d2: []const u8 = "\n";
    bufferedWriterWrite(&emitter.writer, d2);
}

// F2 fix round 1: a portable minimum-literal macro body (token text passed by
// the caller; no sign/magnitude arithmetic here).
fn emitDefineMacroWideLit(emitter: *C89Emitter, a: []const u8, b: []const u8, c: []const u8, lit: []const u8) void {
    var d0: []const u8 = "#define ";
    bufferedWriterWrite(&emitter.writer, d0);
    bufferedWriterWrite(&emitter.writer, a);
    bufferedWriterWrite(&emitter.writer, b);
    bufferedWriterWrite(&emitter.writer, c);
    var d1: []const u8 = " ";
    bufferedWriterWrite(&emitter.writer, d1);
    bufferedWriterWrite(&emitter.writer, lit);
    var d2: []const u8 = "\n";
    bufferedWriterWrite(&emitter.writer, d2);
}

fn emitTaggedUnionType(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var tp = reg.tu_items[@intCast(usize, ty.payload_idx)];
    var base_str = getCTypeName(reg, emitter.mangler, tid);
    var tag_ty = reg.types_items[@intCast(usize, tp.tag_type)];
    var fstart: usize = @intCast(usize, tp.fields_start);
    var fcount: usize = @intCast(usize, tp.fields_count);
    if (tag_ty.kind == TypeKind.enum_type) {
    var tag_ep = reg.en_items[@intCast(usize, tag_ty.payload_idx)];
    var name_buf: [64]u8 = undefined;
    var np: usize = @intCast(usize, 0);
    var pref_tu: []const u8 = "TU_";
    var tui: usize = @intCast(usize, 0);
    while (tui < pref_tu.len and np < @intCast(usize, 63)) : (tui += @intCast(usize, 1)) {
        name_buf[np] = pref_tu[tui]; np += @intCast(usize, 1);
    }
    var bsi: usize = @intCast(usize, 0);
    while (bsi < base_str.len and np < @intCast(usize, 63)) : (bsi += @intCast(usize, 1)) {
        name_buf[np] = base_str[bsi]; np += @intCast(usize, 1);
    }
    if (np > @intCast(usize, 63)) np = @intCast(usize, 63);
    var struct_nid = interner_mod.stringInternerIntern(emitter.interner, name_buf[0..np]);
    var struct_mid = nm_mod.nameManglerMangle(emitter.mangler, struct_nid, @intCast(u8, 2), @intCast(u32, 0));
    var struct_name = interner_mod.stringInternerGet(emitter.interner, struct_mid);
    var tag_pref_buf: [64]u8 = undefined;
    var tp_pos: usize = @intCast(usize, 0);
    var pref_tag: []const u8 = "zTU_";
    var tgi: usize = @intCast(usize, 0);
    while (tgi < pref_tag.len and tp_pos < @intCast(usize, 63)) : (tgi += @intCast(usize, 1)) {
        tag_pref_buf[tp_pos] = pref_tag[tgi]; tp_pos += @intCast(usize, 1);
    }
    var bgsi: usize = @intCast(usize, 0);
    while (bgsi < base_str.len and tp_pos < @intCast(usize, 63)) : (bgsi += @intCast(usize, 1)) {
        tag_pref_buf[tp_pos] = base_str[bgsi]; tp_pos += @intCast(usize, 1);
    }
    if (tp_pos > @intCast(usize, 63)) tp_pos = @intCast(usize, 63);
    var em_start: usize = @intCast(usize, tag_ep.members_start);
    var em_count: usize = @intCast(usize, tag_ep.members_count);
    var emi: usize = @intCast(usize, 0);
    var sa: []const u8 = "/* Tag constants */\n";
    bufferedWriterWrite(&emitter.writer, sa);
    while (emi < em_count) : (emi += @intCast(usize, 1)) {
        var member = reg.em_items[em_start + emi];
        var mem_buf: [64]u8 = undefined;
        var mp: usize = @intCast(usize, 0);
        var tpi: usize = @intCast(usize, 0);
        while (tpi < tp_pos and mp < @intCast(usize, 63)) : (tpi += @intCast(usize, 1)) {
            mem_buf[mp] = tag_pref_buf[tpi]; mp += @intCast(usize, 1);
        }
        if (mp < @intCast(usize, 63)) { mem_buf[mp] = @intCast(u8, '_'); mp += @intCast(usize, 1); }
        var mem_name = interner_mod.stringInternerGet(emitter.interner, member.name_id);
        var mni: usize = @intCast(usize, 0);
        while (mni < mem_name.len and mp < @intCast(usize, 63)) : (mni += @intCast(usize, 1)) {
            mem_buf[mp] = mem_name[mni]; mp += @intCast(usize, 1);
        }
        if (mp > @intCast(usize, 63)) mp = @intCast(usize, 63);
        var macro_nid = interner_mod.stringInternerIntern(emitter.interner, mem_buf[0..mp]);
        var macro_str = interner_mod.stringInternerGet(emitter.interner, macro_nid);
        var tu_em: []const u8 = "";
        if (member.value > @intCast(u64, 0xFFFFFFFF)) {
            emitDefineMacroWide(emitter, macro_str, tu_em, tu_em, member.value);
        } else {
            emitDefineMacro(emitter, macro_str, tu_em, tu_em, @intCast(u32, member.value));
        }
    }
    var t0a: []const u8 = "struct "; bufferedWriterWrite(&emitter.writer, t0a);
    bufferedWriterWrite(&emitter.writer, base_str);
    var t0: []const u8 = " {\n"; bufferedWriterWrite(&emitter.writer, t0);
    var t1: []const u8 = "\t"; bufferedWriterWrite(&emitter.writer, t1);
    var tag_ctype = getCTypeName(reg, emitter.mangler, tp.tag_type);
    bufferedWriterWrite(&emitter.writer, tag_ctype);
    var t2: []const u8 = " tag;\n"; bufferedWriterWrite(&emitter.writer, t2);
    var t3: []const u8 = "\tunion {\n"; bufferedWriterWrite(&emitter.writer, t3);
    var t4: []const u8 = "\t\tchar _dummy;\n"; bufferedWriterWrite(&emitter.writer, t4);
    } else {
    var fefi: usize = @intCast(usize, 0);
    while (fefi < fcount) : (fefi += @intCast(usize, 1)) {
        var fe = reg.fe_items[fstart + fefi];
        var fname = interner_mod.stringInternerGet(emitter.interner, fe.name_id);
        var tu_us: []const u8 = "_";
        emitDefineMacro(emitter, base_str, tu_us, fname, @intCast(u32, @intCast(u64, fefi)));
    }
    var t5a: []const u8 = "struct "; bufferedWriterWrite(&emitter.writer, t5a);
    bufferedWriterWrite(&emitter.writer, base_str);
    var t5: []const u8 = " {\n"; bufferedWriterWrite(&emitter.writer, t5);
    var t6: []const u8 = "\tunsigned int tag;\n"; bufferedWriterWrite(&emitter.writer, t6);
    var t7: []const u8 = "\tunion {\n"; bufferedWriterWrite(&emitter.writer, t7);
    var t8: []const u8 = "\t\tchar _dummy;\n"; bufferedWriterWrite(&emitter.writer, t8);
    }
    var fi: usize = @intCast(usize, 0);
    while (fi < fcount) : (fi += @intCast(usize, 1)) {
        var fe = reg.fe_items[fstart + fi];
        var ft = reg.types_items[@intCast(usize, fe.type_id)];
        if (ft.kind != TypeKind.void_type) {
            var fe_name = nm_mod.nameManglerMintMember(emitter.mangler, fe.name_id, tid);
            var si1: []const u8 = "\t\tstruct { ";
            bufferedWriterWrite(&emitter.writer, si1);
            var fi_type = getCTypeName(reg, emitter.mangler, fe.type_id);
            bufferedWriterWrite(&emitter.writer, fi_type);
            var si2: []const u8 = " _0; } ";
            bufferedWriterWrite(&emitter.writer, si2);
            bufferedWriterWrite(&emitter.writer, fe_name);
            var si3: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, si3);
        }
    }
    var sp1: []const u8 = "\t} payload;\n"; bufferedWriterWrite(&emitter.writer, sp1);
    var sp2: []const u8 = "};\n"; bufferedWriterWrite(&emitter.writer, sp2);
}

fn emitStructType(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var mangled_name = getCTypeName(reg, emitter.mangler, tid);
    if (type_mod.typeRegistryIsPacked(reg, tid)) {
        var psz: u32 = ty.size;
        if (psz == @intCast(u32, 0)) psz = @intCast(u32, 1);
        var es0p: []const u8 = "typedef struct {\n\tunsigned char _[";
        bufferedWriterWrite(&emitter.writer, es0p);
        bfWriteU32(&emitter.writer, psz);
        var es1p: []const u8 = "];\n} ";
        bufferedWriterWrite(&emitter.writer, es1p);
        bufferedWriterWrite(&emitter.writer, mangled_name);
        var es2p: []const u8 = ";\n";
        bufferedWriterWrite(&emitter.writer, es2p);
        return;
    }
    var sp = reg.st_items[@intCast(usize, ty.payload_idx)];
    var fstart: usize = @intCast(usize, sp.fields_start);
    var fcount: usize = @intCast(usize, sp.fields_count);
    var es0a: []const u8 = "struct "; bufferedWriterWrite(&emitter.writer, es0a);
    bufferedWriterWrite(&emitter.writer, mangled_name);
    var es0: []const u8 = " {\n"; bufferedWriterWrite(&emitter.writer, es0);
    if (fcount == 0) {
        var es0z: []const u8 = "\tunsigned char _[1];\n"; bufferedWriterWrite(&emitter.writer, es0z);
    }
    var i: usize = @intCast(usize, 0);
    while (i < fcount) : (i += @intCast(usize, 1)) {
        var fe = reg.fe_items[fstart + i];
        var fe_m: []const u8 = "FE:"; pal.measureMarkerWrite(fe_m);
        var fe_nb: [10]u8 = undefined; var fe_nl = itoa_mod.itoa(fe.name_id, fe_nb[0..]); var fe_ns: usize = @intCast(usize, 9) - @intCast(usize, fe_nl); pal.measureMarkerWrite(fe_nb[fe_ns..@intCast(usize, 9)]);
        var fe_c: []const u8 = ":"; pal.measureMarkerWriteInt(fe_c, fe.type_id);
        var fname = nm_mod.nameManglerMintField(emitter.mangler, fe.name_id, tid);
        var ftype = getCTypeName(reg, emitter.mangler, fe.type_id);
        if (fe.type_id != type_mod.TYPE_VOID) {
            var es1: []const u8 = "\t"; bufferedWriterWrite(&emitter.writer, es1);
            bufferedWriterWrite(&emitter.writer, ftype);
            var es2: []const u8 = " "; bufferedWriterWrite(&emitter.writer, es2);
            bufferedWriterWrite(&emitter.writer, fname);
            var es3: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, es3);
        }
    }
    var es4: []const u8 = "};\n"; bufferedWriterWrite(&emitter.writer, es4);
    var es_m: []const u8 = "ES:n"; pal.markerWriteInt(es_m, type_mod.typeRegistryCNameIdGet(reg, tid));
}

fn emitUnionType(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var mangled_name = getCTypeName(reg, emitter.mangler, tid);
    if (ty.kind == TypeKind.packed_union_type) {
        var psz: u32 = ty.size;
        if (psz == @intCast(u32, 0)) psz = @intCast(u32, 1);
        var es0p: []const u8 = "typedef struct {\n\tunsigned char _[";
        bufferedWriterWrite(&emitter.writer, es0p);
        bfWriteU32(&emitter.writer, psz);
        var es1p: []const u8 = "];\n} ";
        bufferedWriterWrite(&emitter.writer, es1p);
        bufferedWriterWrite(&emitter.writer, mangled_name);
        var es2p: []const u8 = ";\n";
        bufferedWriterWrite(&emitter.writer, es2p);
        return;
    }
    var up = reg.un_items[@intCast(usize, ty.payload_idx)];
    var fstart: usize = @intCast(usize, up.fields_start);
    var fcount: usize = @intCast(usize, up.fields_count);
    var es0a = aggregateKeyword(ty.kind); bufferedWriterWrite(&emitter.writer, es0a);
    bufferedWriterWrite(&emitter.writer, mangled_name);
    var es0: []const u8 = " {\n"; bufferedWriterWrite(&emitter.writer, es0);
    var i: usize = @intCast(usize, 0);
    while (i < fcount) : (i += 1) {
        var fe = reg.fe_items[fstart + i];
        if (fe.type_id != type_mod.TYPE_VOID) {
            var fname = nm_mod.nameManglerMintMember(emitter.mangler, fe.name_id, tid);
            var ftype = getCTypeName(reg, emitter.mangler, fe.type_id);
            var es1: []const u8 = "\t"; bufferedWriterWrite(&emitter.writer, es1);
            bufferedWriterWrite(&emitter.writer, ftype);
            var es2: []const u8 = " "; bufferedWriterWrite(&emitter.writer, es2);
            bufferedWriterWrite(&emitter.writer, fname);
            var es3: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, es3);
        }
    }
    var es4: []const u8 = "};\n"; bufferedWriterWrite(&emitter.writer, es4);
}

fn emitArrayType(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var ap = reg.array_items[@intCast(usize, ty.payload_idx)];
    var ename = getCTypeName(reg, emitter.mangler, ap.elem);
    var aname = getCTypeName(reg, emitter.mangler, tid);
    var a0: []const u8 = "typedef "; bufferedWriterWrite(&emitter.writer, a0);
    bufferedWriterWrite(&emitter.writer, ename);
    var a1: []const u8 = " "; bufferedWriterWrite(&emitter.writer, a1);
    bufferedWriterWrite(&emitter.writer, aname);
    var a2: []const u8 = "["; bufferedWriterWrite(&emitter.writer, a2);
    var buf: [16]u8 = undefined;
    var decl_len = if (ap.length == @intCast(u32, 0)) @intCast(u32, 1) else ap.length;
    var al = itoa_mod.itoa(decl_len, buf[0..]);
    var astart: usize = @intCast(usize, 16) - @intCast(usize, 1) - @intCast(usize, al);
    bufferedWriterWrite(&emitter.writer, buf[astart..@intCast(usize, 16) - @intCast(usize, 1)]);
    var a3: []const u8 = "];\n"; bufferedWriterWrite(&emitter.writer, a3);
}

// Task 4 (z98-print-formatting): tuple types get an anonymous struct C model
// with positional fields `_0`, `_1`, ... (a tuple has no source field names).
// Only tuples that hold a runtime value reach this function (see
// `needed_tuple_set`); registry-only print-args tuples are never emitted.
fn emitTupleType(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var tup = reg.tup_items[@intCast(usize, ty.payload_idx)];
    var name_c = getCTypeName(reg, emitter.mangler, tid);
    var t0: []const u8 = "typedef struct {\n"; bufferedWriterWrite(&emitter.writer, t0);
    var i: usize = @intCast(usize, 0);
    while (i < @intCast(usize, tup.elems_count)) : (i += 1) {
        var et = reg.xt_items[@intCast(usize, tup.elems_start) + i];
        var ec = getCTypeName(reg, emitter.mangler, et);
        var tb: []const u8 = "\t"; bufferedWriterWrite(&emitter.writer, tb);
        bufferedWriterWrite(&emitter.writer, ec);
        var us: []const u8 = " _"; bufferedWriterWrite(&emitter.writer, us);
        var neb: [16]u8 = undefined;
        var nel = itoa_mod.itoa(@intCast(u32, i), neb[0..]);
        var nes: usize = @intCast(usize, 15) - @intCast(usize, nel);
        bufferedWriterWrite(&emitter.writer, neb[nes..@intCast(usize, 15)]);
        var semi: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, semi);
    }
    var t1: []const u8 = "} "; bufferedWriterWrite(&emitter.writer, t1);
    bufferedWriterWrite(&emitter.writer, name_c);
    var t2: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, t2);
}

fn emitTypeDefinition(emitter: *C89Emitter, tid: u32) void {
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    var et_k: [20]u8 = undefined;
    var et_kl = itoa_mod.itoa(@intCast(u32, @enumToInt(ty.kind)), et_k[0..]);
    var et_ks: usize = @intCast(usize, 19) - @intCast(usize, et_kl);
    var etm: []const u8 = "ET:t"; pal.markerWrite(etm);
    var et_t: [20]u8 = undefined;
    var et_tl = itoa_mod.itoa(tid, et_t[0..]);
    var et_ts: usize = @intCast(usize, 19) - @intCast(usize, et_tl);
    pal.markerWrite(et_t[et_ts..@intCast(usize, 19)]);
    var etk: []const u8 = "k"; pal.markerWrite(etk); pal.markerWrite(et_k[et_ks..@intCast(usize, 19)]);
    var etnl: []const u8 = "\n"; pal.markerWrite(etnl);
    if (ty.kind == TypeKind.slice_type) { emitSliceType(emitter, tid); return; }
    if (ty.kind == TypeKind.optional_type) { var vfo1_m: []const u8 = "VFLOW:oTV\n"; pal.markerWrite(vfo1_m); emitOptionalType(emitter, tid); return; }
    if (ty.kind == TypeKind.error_union_type) { emitErrorUnionType(emitter, tid); return; }
    if (ty.kind == TypeKind.error_set_type) { emitErrorSetType(emitter, tid); return; }
    if (ty.kind == TypeKind.tagged_union_type) { emitTaggedUnionType(emitter, tid); return; }
    if (ty.kind == TypeKind.enum_type) { emitEnumType(emitter, tid); return; }
    if (ty.kind == TypeKind.struct_type) { emitStructType(emitter, tid); return; }
    if (ty.kind == TypeKind.union_type) { emitUnionType(emitter, tid); return; }
    if (ty.kind == TypeKind.packed_union_type) { emitUnionType(emitter, tid); return; }
    if (ty.kind == TypeKind.array_type) { emitArrayType(emitter, tid); return; }
    if (ty.kind == TypeKind.tuple_type) { emitTupleType(emitter, tid); return; }
    if (ty.kind == TypeKind.i64_type) { emitInt64Type(emitter, tid); return; }
    if (ty.kind == TypeKind.u64_type) { emitUint64Type(emitter, tid); return; }
    if (ty.kind == TypeKind.f64_type) { emitF64Type(emitter, tid); return; }
    if (ty.kind == TypeKind.fn_type) {
        if ((ty.flags & @intCast(u8, 1)) != @intCast(u8, 0)) { emitFnPtrType(emitter, tid); }
        return;
    }
}

fn emitFnPtrType(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var fp = reg.fn_items[@intCast(usize, ty.payload_idx)];
    var s_td: []const u8 = "typedef "; bufferedWriterWrite(&emitter.writer, s_td);
    var hidden = typeIsPlainArray(reg, fp.return_type);
    if (hidden) {
        var hr: []const u8 = "void";
        bufferedWriterWrite(&emitter.writer, hr);
    } else {
        var ret_c = getCTypeName(reg, emitter.mangler, fp.return_type);
        bufferedWriterWrite(&emitter.writer, ret_c);
    }
    var s_op: []const u8 = " ("; bufferedWriterWrite(&emitter.writer, s_op);
    if ((fp.flags_packed & type_mod.FN_FLAG_STDCALL) != @intCast(u8, 0)) {
        var cc: []const u8 = "Z98_STDCALL ";
        bufferedWriterWrite(&emitter.writer, cc);
    } else {
        var cc: []const u8 = "Z98_CDECL ";
        bufferedWriterWrite(&emitter.writer, cc);
    }
    var s_star: []const u8 = "*"; bufferedWriterWrite(&emitter.writer, s_star);
    var name_c = getCTypeName(reg, emitter.mangler, tid);
    bufferedWriterWrite(&emitter.writer, name_c);
    var s_cp: []const u8 = ")("; bufferedWriterWrite(&emitter.writer, s_cp);
    var fpc: u16 = fp.params_count;
    var fpend: usize = @intCast(usize, fp.params_start) + @intCast(usize, fpc);
    if (hidden) {
        var hc = getCTypeName(reg, emitter.mangler, fp.return_type);
        bufferedWriterWrite(&emitter.writer, hc);
        var hp: []const u8 = " *"; bufferedWriterWrite(&emitter.writer, hp);
    }
    if (fpc == @intCast(u16, 0) or fpend > reg.xt_len) {
        if (!hidden) {
            var s_v: []const u8 = "void"; bufferedWriterWrite(&emitter.writer, s_v);
        }
    } else {
        if (hidden) {
            var s_hc: []const u8 = ", "; bufferedWriterWrite(&emitter.writer, s_hc);
        }
        var pi: usize = @intCast(usize, fp.params_start);
        var firstp: u8 = @intCast(u8, 1);
        while (pi < fpend) : (pi += @intCast(usize, 1)) {
            if (firstp == @intCast(u8, 0)) {
                var s_cm: []const u8 = ", "; bufferedWriterWrite(&emitter.writer, s_cm);
            }
            firstp = @intCast(u8, 0);
            var ptid = reg.xt_items[pi];
            var pcn = getCTypeName(reg, emitter.mangler, ptid);
            bufferedWriterWrite(&emitter.writer, pcn);
        }
    }
    var s_end: []const u8 = ");\n"; bufferedWriterWrite(&emitter.writer, s_end);
}

fn emitErrorSetType(emitter: *C89Emitter, tid: u32) void {
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    var cname = getCTypeName(emitter.registry, emitter.mangler, tid);
    var td: []const u8 = "typedef int "; bufferedWriterWrite(&emitter.writer, td);
    bufferedWriterWrite(&emitter.writer, cname);
    var sc: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, sc);
    if (@intCast(usize, ty.payload_idx) < emitter.registry.es_len) {
        var esp = emitter.registry.es_items[@intCast(usize, ty.payload_idx)];
        var ei: usize = @intCast(usize, 0);
        while (ei < @intCast(usize, esp.tags_count)) : (ei += @intCast(usize, 1)) {
            var mname_id = emitter.registry.xn_items[@intCast(usize, esp.tags_start) + ei];
            var mname = interner_mod.stringInternerGet(emitter.interner, mname_id);
            var reg_code = hash_mod.u32ToU32MapGetOrAddDense(emitter.error_code_registry, mname_id);
            var es_us: []const u8 = "_";
            emitDefineMacro(emitter, cname, es_us, mname, reg_code);
        }
    }
    var nl2: []const u8 = "\n"; bufferedWriterWrite(&emitter.writer, nl2);
}

fn emitErrorCodePrologue(emitter: *C89Emitter) void {
    if (emitter.error_code_registry.count == @intCast(usize, 0)) return;
    var tag_hdr: []const u8 = "/* Error tags */\n";
    bufferedWriterWrite(&emitter.writer, tag_hdr);
    // Task 1 ruling 2: emit in dense reg_code order (GetOrAddDense assigns
    // 1..count), not hash-bucket order, so the shared header line order is
    // deterministic regardless of interner name_id layout. Name->value
    // bindings are unchanged; only the order is.
    var code: u32 = @intCast(u32, 1);
    while (code <= @intCast(u32, emitter.error_code_registry.count)) : (code += @intCast(u32, 1)) {
        var cap: usize = emitter.error_code_registry.capacity;
        var i: usize = @intCast(usize, 0);
        while (i < cap) : (i += @intCast(usize, 1)) {
            if (emitter.error_code_registry.occupied[i] != @intCast(u8, 0)) {
                if (emitter.error_code_registry.values[i] == code) {
                    var name_id = emitter.error_code_registry.keys[i];
                    var name = interner_mod.stringInternerGet(emitter.interner, name_id);
                    var ecp_pre: []const u8 = "ERROR_";
                    var ecp_empty: []const u8 = "";
                    emitDefineMacro(emitter, ecp_pre, ecp_empty, name, code);
                    break;
                }
            }
        }
    }
    var nl2: []const u8 = "\n"; bufferedWriterWrite(&emitter.writer, nl2);
}

fn emitEnumType(emitter: *C89Emitter, tid: u32) void {
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    var mangled_name = getCTypeName(emitter.registry, emitter.mangler, tid);
    var ep = emitter.registry.en_items[@intCast(usize, ty.payload_idx)];
    var ctype = getCTypeName(emitter.registry, emitter.mangler, ep.backing_type);
    var td: []const u8 = "typedef "; bufferedWriterWrite(&emitter.writer, td);
    bufferedWriterWrite(&emitter.writer, ctype);
    var sp: []const u8 = " "; bufferedWriterWrite(&emitter.writer, sp);
    bufferedWriterWrite(&emitter.writer, mangled_name);
    var sc: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, sc);
    var signed_backing = type_mod.typeRegistryIntIsSigned(emitter.registry, ep.backing_type);
    var backing_width: u32 = @intCast(u32, type_mod.typeRegistryIntWidthBits(emitter.registry, ep.backing_type));
    var mi: u16 = @intCast(u16, 0);
    while (mi < ep.members_count) : (mi += @intCast(u16, 1)) {
        var member = emitter.registry.em_items[@intCast(usize, ep.members_start) + @intCast(usize, mi)];
        var mname = interner_mod.stringInternerGet(emitter.interner, member.name_id);
        var uf_us: []const u8 = "_";
        var msv: i64 = @bitCast(i64, member.value);
        if (signed_backing and msv < @intCast(i64, 0)) {
            var magnitude: u64 = @intCast(u64, 0) -% member.value;
            if (backing_width == @intCast(u32, 64) and magnitude == @intCast(u64, 0x8000000000000000)) {
                var i64_min_lit: []const u8 = "Z98_I64_MIN";
                emitDefineMacroWideLit(emitter, mangled_name, uf_us, mname, i64_min_lit);
            } else if (backing_width == @intCast(u32, 32) and magnitude == @intCast(u64, 0x80000000)) {
                var i32_min_lit: []const u8 = "(-2147483647 - 1)";
                emitDefineMacroWideLit(emitter, mangled_name, uf_us, mname, i32_min_lit);
            } else {
                emitDefineMacroWideNeg(emitter, mangled_name, uf_us, mname, magnitude);
            }
        } else {
            emitDefineMacroWide(emitter, mangled_name, uf_us, mname, member.value);
        }
    }
    var nl: []const u8 = "\n"; bufferedWriterWrite(&emitter.writer, nl);
}

// FX14: the Z98 layout model is frozen at 32-bit — i64/u64/f64 are size 8
// align 8. The per-program carrier typedefs pin that alignment with
// `Z98_ALIGN8` (defined in zig_compat.h; `__attribute__((aligned(8)))` on
// gcc/clang/mingw, empty where the compiler's default already is /Zp8 / -zp8),
// so every declaration routed through `getCTypeName` inherits the model
// layout on every supported host compiler.
fn emitInt64Type(emitter: *C89Emitter, tid: u32) void {
    var mangled_name = getCTypeName(emitter.registry, emitter.mangler, tid);
    var td: []const u8 = "typedef z64 "; bufferedWriterWrite(&emitter.writer, td);
    bufferedWriterWrite(&emitter.writer, mangled_name);
    var sc: []const u8 = " Z98_ALIGN8;\n"; bufferedWriterWrite(&emitter.writer, sc);
}

fn emitUint64Type(emitter: *C89Emitter, tid: u32) void {
    var mangled_name = getCTypeName(emitter.registry, emitter.mangler, tid);
    var td: []const u8 = "typedef zu64 "; bufferedWriterWrite(&emitter.writer, td);
    bufferedWriterWrite(&emitter.writer, mangled_name);
    var sc: []const u8 = " Z98_ALIGN8;\n"; bufferedWriterWrite(&emitter.writer, sc);
}

fn emitF64Type(emitter: *C89Emitter, tid: u32) void {
    var mangled_name = getCTypeName(emitter.registry, emitter.mangler, tid);
    var td: []const u8 = "typedef double "; bufferedWriterWrite(&emitter.writer, td);
    bufferedWriterWrite(&emitter.writer, mangled_name);
    var sc: []const u8 = " Z98_ALIGN8;\n"; bufferedWriterWrite(&emitter.writer, sc);
}

fn emitSliceType(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var sp = reg.slice_items[@intCast(usize, ty.payload_idx)];
    var elem_c_name = getCTypeName(reg, emitter.mangler, sp.elem);
    var mangled_c_name = getCTypeName(reg, emitter.mangler, tid);
    var pa: []const u8 = "typedef struct { ";
    bufferedWriterWrite(&emitter.writer, pa);
    bufferedWriterWrite(&emitter.writer, elem_c_name);
    var pb: []const u8 = "* ptr; unsigned int len; } ";
    bufferedWriterWrite(&emitter.writer, pb);
    bufferedWriterWrite(&emitter.writer, mangled_c_name);
    var pc: []const u8 = ";\n";
    bufferedWriterWrite(&emitter.writer, pc);
}
fn emitOptionalType(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var op = reg.opt_items[@intCast(usize, ty.payload_idx)];
    var insta_ot_m: []const u8 = "INSTA:optt"; pal.markerWriteInt(insta_ot_m, op.payload);
    var pay_ty = reg.types_items[@intCast(usize, op.payload)];
    var mangled_c_name = getCTypeName(reg, emitter.mangler, tid);
    if (pay_ty.kind == type_mod.TypeKind.void_type) {
        var vfov_m: []const u8 = "VFLOW:opV\n"; pal.markerWrite(vfov_m);
        var s1: []const u8 = "typedef struct { int has_value; } ";
        bufferedWriterWrite(&emitter.writer, s1);
        bufferedWriterWrite(&emitter.writer, mangled_c_name);
        var s2: []const u8 = ";\n";
        bufferedWriterWrite(&emitter.writer, s2);
        return;
    }
    var pay_c_name = getCTypeName(reg, emitter.mangler, op.payload);
    var s1: []const u8 = "typedef struct { ";
    bufferedWriterWrite(&emitter.writer, s1);
    bufferedWriterWrite(&emitter.writer, pay_c_name);
    var s2: []const u8 = " value; int has_value; } ";
    bufferedWriterWrite(&emitter.writer, s2);
    bufferedWriterWrite(&emitter.writer, mangled_c_name);
    var s3: []const u8 = ";\n";
    bufferedWriterWrite(&emitter.writer, s3);
}

fn emitErrorUnionType(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var ep = reg.eu_items[@intCast(usize, ty.payload_idx)];
    var pay_ty = reg.types_items[@intCast(usize, ep.payload)];
    var pay_c_name = getCTypeName(reg, emitter.mangler, ep.payload);
    var mangled_c_name = getCTypeName(reg, emitter.mangler, tid);
    if (pay_ty.kind == TypeKind.void_type) {
        var s1: []const u8 = "typedef struct { int err; int is_error; } ";
        bufferedWriterWrite(&emitter.writer, s1);
        bufferedWriterWrite(&emitter.writer, mangled_c_name);
        var s3: []const u8 = ";\n";
        bufferedWriterWrite(&emitter.writer, s3);
    } else {
        var s1: []const u8 = "typedef struct { union { ";
        bufferedWriterWrite(&emitter.writer, s1);
        bufferedWriterWrite(&emitter.writer, pay_c_name);
        var s2: []const u8 = " payload; int err; } data; int is_error; } ";
        bufferedWriterWrite(&emitter.writer, s2);
        bufferedWriterWrite(&emitter.writer, mangled_c_name);
        var s3: []const u8 = ";\n";
        bufferedWriterWrite(&emitter.writer, s3);
    }
}

fn emitCallConv(emitter: *C89Emitter, call_conv: u8) void {
    if (call_conv == @intCast(u8, 1)) {
        var cc: []const u8 = "Z98_STDCALL ";
        bufferedWriterWrite(&emitter.writer, cc);
    }
}

fn emitDeclCallConv(emitter: *C89Emitter, call_conv: u8) void {
    if (call_conv == @intCast(u8, 1)) {
        var cc: []const u8 = "Z98_STDCALL ";
        bufferedWriterWrite(&emitter.writer, cc);
    } else {
        var cc: []const u8 = "Z98_CDECL ";
        bufferedWriterWrite(&emitter.writer, cc);
    }
}

// P6: the emit-time `findCalleeFnTypeId` registry scan is DELETED — the callee
// fn type id is a lowering-recorded fact on `CallDirectData`/`TailCallData`
// (`fn_type_id`; recorded by `lower.zig` `lowerCalleeFnTypeId`, the same
// resolution at the owning phase).

// Track1 Task 3R: unwrap a temp holding a fn-pointer value to its fn-type id.
fn tempFnTypeId(emitter: *C89Emitter, temp_id: u32) u32 {
    var tid = getTempTypeByIndex(emitter, temp_id);
    if (tid == @intCast(u32, 0xFFFFFFFF)) return tid;
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    if (ty.kind == TypeKind.ptr_type) {
        var pp = reg.ptr_items[@intCast(usize, ty.payload_idx)];
        var base = reg.types_items[@intCast(usize, pp.base)];
        if (base.kind == TypeKind.fn_type) return pp.base;
    }
    if (ty.kind == TypeKind.fn_type) return tid;
    return @intCast(u32, 0xFFFFFFFF);
}
// Shared indirect-call callee resolution for emission and DCE. Uses the same
// concrete hoisted-type view as `.call` (handles both ptr_type and many_ptr_type)
// so the hidden-result decision cannot diverge from the call spelling.
fn tempCalleeFnReturnType(emitter: *C89Emitter, temp_id: u32) u32 {
    var callee_ty = hoistedTypeOf(emitter, temp_id);
    if (callee_ty == @intCast(u32, 0)) return @intCast(u32, 0);
    var ct = callee_ty;
    var cty = emitter.registry.types_items[@intCast(usize, ct)];
    if (cty.kind == type_mod.TypeKind.ptr_type or cty.kind == type_mod.TypeKind.many_ptr_type) {
        ct = emitter.registry.ptr_items[@intCast(usize, cty.payload_idx)].base;
        cty = emitter.registry.types_items[@intCast(usize, ct)];
    }
    if (cty.kind == type_mod.TypeKind.fn_type) {
        var fp = emitter.registry.fn_items[@intCast(usize, cty.payload_idx)];
        return fp.return_type;
    }
    return @intCast(u32, 0);
}

// One shared predicate for the same-type hidden-result tail-call forward. The
// forward path never reads `tc.result`, so DCE must not declare/protect it.
fn tailCallForwardsHiddenResult(emitter: *C89Emitter, current: *LirFunction, tc: lir_mod.TailCallData) bool {
    if (!hiddenResultEligible(emitter, current.return_type, current.is_extern, current.is_export)) return false;
    if (tc.is_indirect != @intCast(u8, 0)) return false;
    if (tc.is_extern != @intCast(u8, 0)) return false;
    return tc.return_type == current.return_type;
}
// Track1 Task 3R: write a callee expression. A Windows-target stdcall extern
// whose original name is in the exhaustive Win32 provider map and whose exact
// declaring header is visible in the call-site module closure is emitted as a
// direct call (`name`); every other stdcall callee keeps the `FS_...` cast.
fn emitCalleeExpr(emitter: *C89Emitter, fn_type_id: u32, name: []const u8, call_site_module_id: u32, is_extern: u8) void {
    if (fn_type_id != @intCast(u32, 0xFFFFFFFF)) {
        var reg = emitter.registry;
        var ty = reg.types_items[@intCast(usize, fn_type_id)];
        if (ty.kind == TypeKind.fn_type) {
            var fp = reg.fn_items[@intCast(usize, ty.payload_idx)];
            if ((fp.flags_packed & type_mod.FN_FLAG_STDCALL) != @intCast(u8, 0)) {
                if (is_extern == @intCast(u8, 1)) {
                    var required = win32ExternDeclaringHeader(name);
                    if (required.len != @intCast(usize, 0) and
                        moduleClosureHasNamedHeader(emitter, call_site_module_id, required))
                    {
                        bufferedWriterWrite(&emitter.writer, name);
                        return;
                    }
                }
                var cname = getCTypeName(reg, emitter.mangler, fn_type_id);
                var o1: []const u8 = "((";
                bufferedWriterWrite(&emitter.writer, o1);
                bufferedWriterWrite(&emitter.writer, cname);
                var o2: []const u8 = ")";
                bufferedWriterWrite(&emitter.writer, o2);
                bufferedWriterWrite(&emitter.writer, name);
                var o3: []const u8 = ")";
                bufferedWriterWrite(&emitter.writer, o3);
                return;
            }
        }
    }
    bufferedWriterWrite(&emitter.writer, name);
}

// `func_ref` name selection: a referenced extern DEFINITION is emitted under
// its original C symbol, while the pinned cdecl extern DECLARATION value shape
// stays mangled (pre-Task-5 bytes). The two-bit streamed `is_extern` header
// carries the distinction (bit 1 = extern definition / original linkage);
// only the header bytes are read, never the whole function.
//
// Fix round 2: extern definitions are global C symbols, so the name set must
// cover the whole compilation unit, not just the current module's slot window.
// It is built once while the emitter still sees the full `0..fn_slots_len`
// range (`emitSharedHeader` in multi-file mode, `emitModule` in single-file
// mode) and then reused by every `.func_ref`. Building here as a fallback
// assumes the full range too (start == 0); the normal emit paths guarantee it.
fn ensureExternDefinitionSet(emitter: *C89Emitter) void {
    if (emitter.extern_def_set_built != @intCast(u8, 0)) return;
    var total: usize = emitter.fn_slots_start + emitter.fn_slots_len;
    var i: usize = @intCast(usize, 0);
    while (i < total) : (i += @intCast(usize, 1)) {
        var slot = emitter.fn_slots[i];
        var hdr: [13]u8 = undefined;
        spill_mod.spillReadAt(&emitter.spill.spill, slot.disk_offset, hdr[0..]);
        var nm: u32 = @intCast(u32, 0);
        nm = nm | @intCast(u32, hdr[0]);
        nm = nm | (@intCast(u32, hdr[1]) << @intCast(u32, 8));
        nm = nm | (@intCast(u32, hdr[2]) << @intCast(u32, 16));
        nm = nm | (@intCast(u32, hdr[3]) << @intCast(u32, 24));
        if ((hdr[12] & @intCast(u8, 2)) != @intCast(u8, 0)) {
            hash_mod.u32ToU32MapPut(&emitter.extern_def_set, nm, @intCast(u32, 1));
        }
    }
    emitter.extern_def_set_built = @intCast(u8, 1);
}

// F4b: const-init function values are C identifier references. A referenced
// extern DEFINITION (streamed `is_extern` bit 1) is emitted under its original
// C symbol, so the name must be looked up per owning module. This mirrors
// `ensureExternDefinitionSet` (same 13-byte header read) but is module-qualified
// because `funcRefHasExternDefinition` deliberately stays name-only for the
// pinned `func_ref` paths.
fn constInitHasExternDefinition(emitter: *C89Emitter, name_id: u32, module_id: u32) bool {
    var total: usize = emitter.fn_slots_start + emitter.fn_slots_len;
    var i: usize = @intCast(usize, 0);
    while (i < total) : (i += @intCast(usize, 1)) {
        var slot = emitter.fn_slots[i];
        var hdr: [13]u8 = undefined;
        spill_mod.spillReadAt(&emitter.spill.spill, slot.disk_offset, hdr[0..]);
        var nm: u32 = @intCast(u32, 0);
        nm = nm | @intCast(u32, hdr[0]);
        nm = nm | (@intCast(u32, hdr[1]) << @intCast(u32, 8));
        nm = nm | (@intCast(u32, hdr[2]) << @intCast(u32, 16));
        nm = nm | (@intCast(u32, hdr[3]) << @intCast(u32, 24));
        if (nm != name_id) continue;
        var mid: u32 = @intCast(u32, 0);
        mid = mid | @intCast(u32, hdr[4]);
        mid = mid | (@intCast(u32, hdr[5]) << @intCast(u32, 8));
        mid = mid | (@intCast(u32, hdr[6]) << @intCast(u32, 16));
        mid = mid | (@intCast(u32, hdr[7]) << @intCast(u32, 24));
        if (mid != module_id) continue;
        if ((hdr[12] & @intCast(u8, 2)) != @intCast(u8, 0)) return true;
    }
    return false;
}

// H1: the header-declared sibling of F4b. A body-less same-module extern
// DECLARATION (streamed `is_extern` bit 0, `is_extern == 1`) is also a C
// identifier reference to a definition owned elsewhere, but the emitter
// synthesizes no prototype for it: forward declarations skip `is_extern & 1`.
// Only when the owning module itself carries a C header that survives target
// pruning is the declaration's original C symbol visible; header-less (or
// POSIX-pruned-on-Windows) declaration aliases keep their existing mangled
// known-failure shape. Direct includes, not the import closure, keep the
// predicate aligned with the module header that actually spells the prototype.
// The lookup stays module-qualified so a same-name slot in another module
// cannot alias the target.
fn moduleHasVisibleCInclude(emitter: *C89Emitter, module_id: u32) bool {
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    if (@intCast(usize, module_id) >= mods.len) return false;
    var m = mods[@intCast(usize, module_id)];
    var ci: usize = @intCast(usize, 0);
    while (ci < m.c_includes.len) : (ci += @intCast(usize, 1)) {
        var inc_str = interner_mod.stringInternerGet(emitter.interner, m.c_includes.items[ci]);
        if (emitter.module_reg.target_is_windows and cinclude.cincludeIsPosixOnly(inc_str)) continue;
        return true;
    }
    return false;
}

fn constInitHasVisibleExternDeclaration(emitter: *C89Emitter, name_id: u32, module_id: u32) bool {
    if (!moduleHasVisibleCInclude(emitter, module_id)) return false;
    var total: usize = emitter.fn_slots_start + emitter.fn_slots_len;
    var i: usize = @intCast(usize, 0);
    while (i < total) : (i += @intCast(usize, 1)) {
        var slot = emitter.fn_slots[i];
        var hdr: [13]u8 = undefined;
        spill_mod.spillReadAt(&emitter.spill.spill, slot.disk_offset, hdr[0..]);
        var nm: u32 = @intCast(u32, 0);
        nm = nm | @intCast(u32, hdr[0]);
        nm = nm | (@intCast(u32, hdr[1]) << @intCast(u32, 8));
        nm = nm | (@intCast(u32, hdr[2]) << @intCast(u32, 16));
        nm = nm | (@intCast(u32, hdr[3]) << @intCast(u32, 24));
        if (nm != name_id) continue;
        var mid: u32 = @intCast(u32, 0);
        mid = mid | @intCast(u32, hdr[4]);
        mid = mid | (@intCast(u32, hdr[5]) << @intCast(u32, 8));
        mid = mid | (@intCast(u32, hdr[6]) << @intCast(u32, 16));
        mid = mid | (@intCast(u32, hdr[7]) << @intCast(u32, 24));
        if (mid != module_id) continue;
        if ((hdr[12] & @intCast(u8, 1)) != @intCast(u8, 0)) return true;
    }
    return false;
}

fn funcRefHasExternDefinition(emitter: *C89Emitter, name_id: u32) bool {
    ensureExternDefinitionSet(emitter);
    return hash_mod.u32ToU32MapGet(&emitter.extern_def_set, name_id) != null;
}

// D3-7: shared parameter-list emitter. `want_names`=0 reproduces the forward
// declaration (types only); 1 reproduces the definition (`<ctype> <name>`).
// Empty list emits `...`/`void`; a non-empty variadic list gets a `, ...` tail.
fn emitParamList(emitter: *C89Emitter, params: []LirParam, is_variadic: u8, want_names: u8, fn_scope: u32) void {
    if (params.len == @intCast(usize, 0)) {
        if (is_variadic != @intCast(u8, 0)) {
            var vd0: []const u8 = "...";
            bufferedWriterWrite(&emitter.writer, vd0);
        } else {
            var vd1: []const u8 = "void";
            bufferedWriterWrite(&emitter.writer, vd1);
        }
        return;
    }
    var pi: usize = @intCast(usize, 0);
    while (pi < params.len) : (pi += @intCast(usize, 1)) {
        if (pi > @intCast(usize, 0)) {
            var cm: []const u8 = ", ";
            bufferedWriterWrite(&emitter.writer, cm);
        }
        var param = params[pi];
        var pt_c = getCTypeName(emitter.registry, emitter.mangler, param.type_id);
        bufferedWriterWrite(&emitter.writer, pt_c);
        if (want_names != @intCast(u8, 0)) {
            var sp2: []const u8 = " ";
            bufferedWriterWrite(&emitter.writer, sp2);
            var pn = nm_mod.nameManglerMintLocal(emitter.mangler, param.name_id, fn_scope);
            bufferedWriterWrite(&emitter.writer, pn);
        }
    }
    if (is_variadic != @intCast(u8, 0)) {
        var cm2: []const u8 = ", ";
        bufferedWriterWrite(&emitter.writer, cm2);
        var vd2: []const u8 = "...";
        bufferedWriterWrite(&emitter.writer, vd2);
    }
}

pub fn emitFunctionSignature(emitter: *C89Emitter, lir_fn: *LirFunction) void {
    var orig = interner_mod.stringInternerGet(emitter.interner, lir_fn.name_id);

     var fwdm: []const u8 = "FWD:n="; pal.measureMarkerWrite(fwdm); var fwdnb: [10]u8 = undefined; var fwdnl = itoa_mod.itoa(lir_fn.name_id, fwdnb[0..]); var fwdns: usize = @intCast(usize, 9) - @intCast(usize, fwdnl); pal.measureMarkerWrite(fwdnb[fwdns..@intCast(usize, 9)]); var fwdmm: []const u8 = " m="; pal.measureMarkerWrite(fwdmm); var fwdmb: [10]u8 = undefined; var fwdml = itoa_mod.itoa(lir_fn.module_id, fwdmb[0..]); var fwdms: usize = @intCast(usize, 9) - @intCast(usize, fwdml); pal.measureMarkerWrite(fwdmb[fwdms..@intCast(usize, 9)]); var fwdnl2: []const u8 = "\n"; pal.measureMarkerWrite(fwdnl2);
    var fn_mid = nm_mod.nameManglerMangle(emitter.mangler, lir_fn.name_id, @intCast(u8, 0), lir_fn.module_id);
    var fn_name = interner_mod.stringInternerGet(emitter.interner, fn_mid);
     if (lir_fn.is_extern != @intCast(u8, 0)) { fn_name = orig; }

    var sc: []const u8 = "/* ";
    bufferedWriterWrite(&emitter.writer, sc);
    bufferedWriterWrite(&emitter.writer, orig);
    var sd: []const u8 = " */\n";
    bufferedWriterWrite(&emitter.writer, sd);

    var hidden = hiddenResultEligible(emitter, lir_fn.return_type, lir_fn.is_extern, lir_fn.is_export);
    if (hidden) {
        var hr: []const u8 = "void";
        bufferedWriterWrite(&emitter.writer, hr);
    } else {
        var ret_c = getCTypeName(emitter.registry, emitter.mangler, lir_fn.return_type);
        bufferedWriterWrite(&emitter.writer, ret_c);
    }
    var sp: []const u8 = " ";
    bufferedWriterWrite(&emitter.writer, sp);

    emitDeclCallConv(emitter, lir_fn.call_conv);

    bufferedWriterWrite(&emitter.writer, fn_name);

    var op: []const u8 = "(";
    bufferedWriterWrite(&emitter.writer, op);

    if (hidden) {
        var hc = getCTypeName(emitter.registry, emitter.mangler, lir_fn.return_type);
        bufferedWriterWrite(&emitter.writer, hc);
        var hp: []const u8 = " *Z98_array_result";
        bufferedWriterWrite(&emitter.writer, hp);
    }
    if (hidden) {
        if (lir_fn.params.len > @intCast(usize, 0)) {
            var hcm: []const u8 = ", ";
            bufferedWriterWrite(&emitter.writer, hcm);
            emitParamList(emitter, lir_fn.params.items[0..lir_fn.params.len], lir_fn.is_variadic, @intCast(u8, 1), nm_mod.nameManglerFnScope(emitter.mangler, lir_fn.name_id, lir_fn.module_id));
        } else if (lir_fn.is_variadic != @intCast(u8, 0)) {
            var hcv: []const u8 = ", ...";
            bufferedWriterWrite(&emitter.writer, hcv);
        }
    } else {
        emitParamList(emitter, lir_fn.params.items[0..lir_fn.params.len], lir_fn.is_variadic, @intCast(u8, 1), nm_mod.nameManglerFnScope(emitter.mangler, lir_fn.name_id, lir_fn.module_id));
    }

    var cl: []const u8 = ") {\n";
    bufferedWriterWrite(&emitter.writer, cl);
    emitter.indent += @intCast(u32, 1);
}

fn emitFunctionForwardDecl(emitter: *C89Emitter, lir_fn: LirFunction) void {
    var hidden = hiddenResultEligible(emitter, lir_fn.return_type, lir_fn.is_extern, lir_fn.is_export);
    if (hidden) {
        var hr: []const u8 = "void";
        bufferedWriterWrite(&emitter.writer, hr);
    } else {
        var ret_c = getCTypeName(emitter.registry, emitter.mangler, lir_fn.return_type);
        bufferedWriterWrite(&emitter.writer, ret_c);
    }
    var sp: []const u8 = " ";
    bufferedWriterWrite(&emitter.writer, sp);
    emitDeclCallConv(emitter, lir_fn.call_conv);
    var fn_mid = nm_mod.nameManglerMangle(emitter.mangler, lir_fn.name_id, @intCast(u8, 0), lir_fn.module_id);
    var fn_name = interner_mod.stringInternerGet(emitter.interner, fn_mid);
    if (lir_fn.is_extern != @intCast(u8, 0)) {
        var orig_c = interner_mod.stringInternerGet(emitter.interner, lir_fn.name_id);
        fn_name = orig_c;
    }
    bufferedWriterWrite(&emitter.writer, fn_name);
    var op: []const u8 = "(";
    bufferedWriterWrite(&emitter.writer, op);
    if (hidden) {
        var hc = getCTypeName(emitter.registry, emitter.mangler, lir_fn.return_type);
        bufferedWriterWrite(&emitter.writer, hc);
        var hp: []const u8 = " *";
        bufferedWriterWrite(&emitter.writer, hp);
    }
    if (hidden) {
        if (lir_fn.params.len > @intCast(usize, 0)) {
            var hcm: []const u8 = ", ";
            bufferedWriterWrite(&emitter.writer, hcm);
            emitParamList(emitter, lir_fn.params.items[0..lir_fn.params.len], lir_fn.is_variadic, @intCast(u8, 0), nm_mod.nameManglerFnScope(emitter.mangler, lir_fn.name_id, lir_fn.module_id));
        } else if (lir_fn.is_variadic != @intCast(u8, 0)) {
            var hcv: []const u8 = ", ...";
            bufferedWriterWrite(&emitter.writer, hcv);
        }
    } else {
        emitParamList(emitter, lir_fn.params.items[0..lir_fn.params.len], lir_fn.is_variadic, @intCast(u8, 0), nm_mod.nameManglerFnScope(emitter.mangler, lir_fn.name_id, lir_fn.module_id));
    }
    var rp: []const u8 = ");\n";
    bufferedWriterWrite(&emitter.writer, rp);
}

// Warning-clean origin for `extern "c" fn`: a module that carries no @cInclude
// has no platform header to supply the C prototype (e.g. the compiler's own
// pal.zig calls fopen/fwrite/... directly). Emit a C89 old-style declaration
// (return type + `()`), which is the conforming way to declare an external
// function whose platform prototype is not visible: it resolves
// -Wimplicit-function-declaration, cannot conflict with a libc built-in
// (fwrite's real first parameter is `const void*`, not the Z98 `[*]const u8`),
// and stays ABI-correct because every such extern takes only promotion-stable
// types (pointers, ints, doubles). Modules WITH @cInclude keep relying on their
// platform headers (std_os_prelude.h / net_prelude.h / <stdio.h> etc.), exactly
// as the preludes document.
fn emitExternDeclFor(emitter: *C89Emitter, name_id: u32, return_type: u32, call_conv: u8) void {
    if (funcRefHasExternDefinition(emitter, name_id)) return;
    var ret_c = getCTypeName(emitter.registry, emitter.mangler, return_type);
    if (return_type < @intCast(u32, emitter.registry.types_len)) {
        var ret_ty = emitter.registry.types_items[@intCast(usize, return_type)];
        if (ret_ty.kind == type_mod.TypeKind.optional_type) {
            // A Z98 optional-C-ABI return is the payload itself (fopen's
            // `?*void` is a plain `void*`); the optional struct is a Z98
            // value-model detail, not the C ABI return type.
            var ret_pay = emitter.registry.opt_items[@intCast(usize, ret_ty.payload_idx)].payload;
            if (ret_pay < @intCast(u32, emitter.registry.types_len) and
                emitter.registry.types_items[@intCast(usize, ret_pay)].kind == type_mod.TypeKind.void_type)
            {
                var rv: []const u8 = "void";
                bufferedWriterWrite(&emitter.writer, rv);
            } else {
                var rpc = getCTypeName(emitter.registry, emitter.mangler, ret_pay);
                bufferedWriterWrite(&emitter.writer, rpc);
            }
        } else {
            bufferedWriterWrite(&emitter.writer, ret_c);
        }
    } else {
        bufferedWriterWrite(&emitter.writer, ret_c);
    }
    var sp: []const u8 = " ";
    bufferedWriterWrite(&emitter.writer, sp);
    emitCallConv(emitter, call_conv);
    var orig = interner_mod.stringInternerGet(emitter.interner, name_id);
    bufferedWriterWrite(&emitter.writer, orig);
    var op: []const u8 = "();\n";
    bufferedWriterWrite(&emitter.writer, op);
}

// A module's header transitively includes its dependency headers, so a
// dependency's @cInclude (net_prelude.h, <stdio.h>, ...) is visible in this
// module's .c too. Only a dependency-closure with no @cInclude at all is safe
// for emitter-supplied extern declarations.
fn moduleClosureHasCIncludes(emitter: *C89Emitter, module_id: u32) bool {
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    var n: usize = mods.len;
    if (n > @intCast(usize, 256)) return true;
    var seen: [256]u8 = undefined;
    var stack: [256]u32 = undefined;
    var zi: usize = @intCast(usize, 0);
    while (zi < n) : (zi += @intCast(usize, 1)) { seen[zi] = @intCast(u8, 0); }
    var sp: usize = @intCast(usize, 0);
    seen[@intCast(usize, module_id)] = @intCast(u8, 1);
    stack[sp] = module_id;
    sp += @intCast(usize, 1);
    while (sp > @intCast(usize, 0)) {
        sp -= @intCast(usize, 1);
        var mid = stack[sp];
        var m = mods[@intCast(usize, mid)];
        if (m.c_includes.len != @intCast(usize, 0)) return true;
        var ei: usize = @intCast(usize, m.imports_start) + @intCast(usize, m.import_count);
        var si: usize = @intCast(usize, m.imports_start);
        while (si < ei) : (si += @intCast(usize, 1)) {
            var dep = emitter.module_reg.import_edges_items[si];
            if (dep < n and seen[@intCast(usize, dep)] == @intCast(u8, 0)) {
                seen[@intCast(usize, dep)] = @intCast(u8, 1);
                if (sp < @intCast(usize, 256)) {
                    stack[sp] = dep;
                    sp += @intCast(usize, 1);
                }
            }
        }
    }
    return false;
}

// F7/D23: exhaustive Win32 stdcall extern inventory (Task 7a, 158 declaration
// lines / 121 unique names). Each entry maps the original Z98 extern name to
// the exact header that declares it. `close_os` deliberately has no Windows
// provider (the Windows branch uses `closesocket`), so its empty header keeps
// the call on the cast path. Unknown/unmapped names fail closed to the cast.
const Win32ExternHeaderEntry = struct {
    name: []const u8,
    header: []const u8,
};

const win32_extern_header_map = [_]Win32ExternHeaderEntry{
    .{ .name = "AdjustWindowRect", .header = "windows.h" },
    .{ .name = "BitBlt", .header = "windows.h" },
    .{ .name = "ClientToScreen", .header = "windows.h" },
    .{ .name = "CloseClipboard", .header = "windows.h" },
    .{ .name = "CloseHandle", .header = "windows.h" },
    .{ .name = "ContinueDebugEvent", .header = "windows.h" },
    .{ .name = "CreateBitmap", .header = "windows.h" },
    .{ .name = "CreateCompatibleBitmap", .header = "windows.h" },
    .{ .name = "CreateCompatibleDC", .header = "windows.h" },
    .{ .name = "CreateFileA", .header = "windows.h" },
    .{ .name = "CreateProcessA", .header = "windows.h" },
    .{ .name = "CreateSolidBrush", .header = "windows.h" },
    .{ .name = "CreateWindowExA", .header = "windows.h" },
    .{ .name = "DefWindowProcA", .header = "windows.h" },
    .{ .name = "DeleteDC", .header = "windows.h" },
    .{ .name = "DeleteFileA", .header = "windows.h" },
    .{ .name = "DeleteObject", .header = "windows.h" },
    .{ .name = "DestroyWindow", .header = "windows.h" },
    .{ .name = "DispatchMessageA", .header = "windows.h" },
    .{ .name = "EmptyClipboard", .header = "windows.h" },
    .{ .name = "FillRect", .header = "windows.h" },
    .{ .name = "FindClose", .header = "windows.h" },
    .{ .name = "FindFirstFileA", .header = "windows.h" },
    .{ .name = "FindNextFileA", .header = "windows.h" },
    .{ .name = "FlushFileBuffers", .header = "windows.h" },
    .{ .name = "FlushInstructionCache", .header = "windows.h" },
    .{ .name = "FreeLibrary", .header = "windows.h" },
    .{ .name = "GetAsyncKeyState", .header = "windows.h" },
    .{ .name = "GetClientRect", .header = "windows.h" },
    .{ .name = "GetClipboardData", .header = "windows.h" },
    .{ .name = "GetCurrentDirectoryA", .header = "windows.h" },
    .{ .name = "GetCurrentProcess", .header = "windows.h" },
    .{ .name = "GetDC", .header = "windows.h" },
    .{ .name = "GetDeviceCaps", .header = "windows.h" },
    .{ .name = "GetEnvironmentVariableA", .header = "windows.h" },
    .{ .name = "GetFileAttributesA", .header = "windows.h" },
    .{ .name = "GetForegroundWindow", .header = "windows.h" },
    .{ .name = "GetKeyState", .header = "windows.h" },
    .{ .name = "GetModuleFileNameA", .header = "windows.h" },
    .{ .name = "GetModuleHandleA", .header = "windows.h" },
    .{ .name = "GetProcAddress", .header = "windows.h" },
    .{ .name = "GetStdHandle", .header = "windows.h" },
    .{ .name = "GetStockObject", .header = "windows.h" },
    .{ .name = "GetTextMetricsA", .header = "windows.h" },
    .{ .name = "GetThreadContext", .header = "windows.h" },
    .{ .name = "GetTickCount", .header = "windows.h" },
    .{ .name = "GetUpdateRect", .header = "windows.h" },
    .{ .name = "GlobalAlloc", .header = "windows.h" },
    .{ .name = "GlobalFree", .header = "windows.h" },
    .{ .name = "GlobalLock", .header = "windows.h" },
    .{ .name = "GlobalSize", .header = "windows.h" },
    .{ .name = "GlobalUnlock", .header = "windows.h" },
    .{ .name = "IsWindow", .header = "windows.h" },
    .{ .name = "IsWindowVisible", .header = "windows.h" },
    .{ .name = "LoadCursorA", .header = "windows.h" },
    .{ .name = "LoadLibraryA", .header = "windows.h" },
    .{ .name = "MessageBoxA", .header = "windows.h" },
    .{ .name = "MoveFileA", .header = "windows.h" },
    .{ .name = "MsgWaitForMultipleObjectsEx", .header = "windows.h" },
    .{ .name = "OpenClipboard", .header = "windows.h" },
    .{ .name = "PeekMessageA", .header = "windows.h" },
    .{ .name = "PostMessageA", .header = "windows.h" },
    .{ .name = "PostQuitMessage", .header = "windows.h" },
    .{ .name = "QueryPerformanceCounter", .header = "windows.h" },
    .{ .name = "QueryPerformanceFrequency", .header = "windows.h" },
    .{ .name = "ReadFile", .header = "windows.h" },
    .{ .name = "ReadProcessMemory", .header = "windows.h" },
    .{ .name = "RegisterClassA", .header = "windows.h" },
    .{ .name = "ReleaseDC", .header = "windows.h" },
    .{ .name = "SelectObject", .header = "windows.h" },
    .{ .name = "SetBkMode", .header = "windows.h" },
    .{ .name = "SetClipboardData", .header = "windows.h" },
    .{ .name = "SetDIBitsToDevice", .header = "windows.h" },
    .{ .name = "SetForegroundWindow", .header = "windows.h" },
    .{ .name = "SetTextColor", .header = "windows.h" },
    .{ .name = "SetThreadContext", .header = "windows.h" },
    .{ .name = "SetWindowLongA", .header = "windows.h" },
    .{ .name = "SetWindowPos", .header = "windows.h" },
    .{ .name = "SetWindowTextA", .header = "windows.h" },
    .{ .name = "ShowWindow", .header = "windows.h" },
    .{ .name = "StretchDIBits", .header = "windows.h" },
    .{ .name = "TerminateProcess", .header = "windows.h" },
    .{ .name = "TextOutA", .header = "windows.h" },
    .{ .name = "TranslateMessage", .header = "windows.h" },
    .{ .name = "UnregisterClassA", .header = "windows.h" },
    .{ .name = "UpdateWindow", .header = "windows.h" },
    .{ .name = "VirtualAlloc", .header = "windows.h" },
    .{ .name = "VirtualFree", .header = "windows.h" },
    .{ .name = "WaitForDebugEvent", .header = "windows.h" },
    .{ .name = "WriteFile", .header = "windows.h" },
    .{ .name = "WriteProcessMemory", .header = "windows.h" },
    .{ .name = "WSACleanup", .header = "winsock.h" },
    .{ .name = "WSAGetLastError", .header = "winsock.h" },
    .{ .name = "WSAStartup", .header = "winsock.h" },
    .{ .name = "accept_os", .header = "net_prelude.h" },
    .{ .name = "bind", .header = "winsock.h" },
    .{ .name = "closesocket", .header = "winsock.h" },
    .{ .name = "connect_os", .header = "net_prelude.h" },
    .{ .name = "gethostbyname", .header = "winsock.h" },
    .{ .name = "getsockopt", .header = "winsock.h" },
    .{ .name = "htonl", .header = "winsock.h" },
    .{ .name = "htons", .header = "winsock.h" },
    .{ .name = "ioctlsocket", .header = "winsock.h" },
    .{ .name = "listen", .header = "winsock.h" },
    .{ .name = "recv_os", .header = "net_prelude.h" },
    .{ .name = "recvfrom", .header = "winsock.h" },
    .{ .name = "select_os", .header = "net_prelude.h" },
    .{ .name = "send_os", .header = "net_prelude.h" },
    .{ .name = "sendto", .header = "winsock.h" },
    .{ .name = "setsockopt", .header = "winsock.h" },
    .{ .name = "shutdown", .header = "winsock.h" },
    .{ .name = "socket", .header = "winsock.h" },
    .{ .name = "timeBeginPeriod", .header = "mmsystem.h" },
    .{ .name = "timeEndPeriod", .header = "mmsystem.h" },
    .{ .name = "waveOutClose", .header = "mmsystem.h" },
    .{ .name = "waveOutOpen", .header = "mmsystem.h" },
    .{ .name = "waveOutPrepareHeader", .header = "mmsystem.h" },
    .{ .name = "waveOutReset", .header = "mmsystem.h" },
    .{ .name = "waveOutUnprepareHeader", .header = "mmsystem.h" },
    .{ .name = "waveOutWrite", .header = "mmsystem.h" },
    .{ .name = "close_os", .header = "" },
};

fn win32ExternDeclaringHeader(name: []const u8) []const u8 {
    var i: usize = @intCast(usize, 0);
    while (i < win32_extern_header_map.len) : (i += @intCast(usize, 1)) {
        if (mem_mod.mem_eql(win32_extern_header_map[i].name, name)) {
            return win32_extern_header_map[i].header;
        }
    }
    return "";
}

// Strip the `@cInclude` quoting so `<windows.h>` and `"windows.h"` compare
// equal. Only the wrapper is removed; the header name itself is compared whole.
fn cincludeHeaderBase(inc_str: []const u8) []const u8 {
    var s = inc_str;
    if (s.len > @intCast(usize, 0) and (s[0] == @intCast(u8, '<') or s[0] == @intCast(u8, '"'))) {
        s = s[1..];
    }
    if (s.len > @intCast(usize, 0) and (s[s.len - @intCast(usize, 1)] == @intCast(u8, '>') or s[s.len - @intCast(usize, 1)] == @intCast(u8, '"'))) {
        s = s[0..s.len - @intCast(usize, 1)];
    }
    return s;
}

// The accepted provider set: a direct named header, plus the platform preludes
// that include it under `_WIN32` (spec F7 step 2). `net_prelude.h` is also the
// winsock provider. No other include authorizes a direct Win32 call.
fn cincludeProvidesNamedHeader(inc_str: []const u8, required_header: []const u8) bool {
    if (mem_mod.mem_eql(inc_str, required_header)) return true;
    if (mem_mod.mem_eql(required_header, "windows.h")) {
        return mem_mod.mem_eql(inc_str, "std_os_prelude.h") or
            mem_mod.mem_eql(inc_str, "std_time_prelude.h") or
            mem_mod.mem_eql(inc_str, "std_page_prelude.h") or
            mem_mod.mem_eql(inc_str, "net_prelude.h");
    }
    if (mem_mod.mem_eql(required_header, "winsock.h")) {
        return mem_mod.mem_eql(inc_str, "net_prelude.h");
    }
    return false;
}

// Walk the call-site module's import closure for the exact declaring header.
// Unlike `moduleClosureHasCIncludes`, this is not satisfied by an unrelated
// include: the required header (or an authorized prelude provider) must be
// present. Windows target only; POSIX-only includes are pruned like the header
// emitter. Fails closed on an out-of-range/oversized graph.
fn moduleClosureHasNamedHeader(emitter: *C89Emitter, module_id: u32, required_header: []const u8) bool {
    if (!emitter.module_reg.target_is_windows) return false;
    if (required_header.len == @intCast(usize, 0)) return false;
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    var n: usize = mods.len;
    if (n > @intCast(usize, 256)) return false;
    if (@intCast(usize, module_id) >= n) return false;
    var seen: [256]u8 = undefined;
    var stack: [256]u32 = undefined;
    var zi: usize = @intCast(usize, 0);
    while (zi < n) : (zi += @intCast(usize, 1)) { seen[zi] = @intCast(u8, 0); }
    var sp: usize = @intCast(usize, 0);
    seen[@intCast(usize, module_id)] = @intCast(u8, 1);
    stack[sp] = module_id;
    sp += @intCast(usize, 1);
    while (sp > @intCast(usize, 0)) {
        sp -= @intCast(usize, 1);
        var mid = stack[sp];
        var m = mods[@intCast(usize, mid)];
        var ci: usize = @intCast(usize, 0);
        while (ci < m.c_includes.len) : (ci += @intCast(usize, 1)) {
            var inc_str = interner_mod.stringInternerGet(emitter.interner, m.c_includes.items[ci]);
            if (cinclude.cincludeIsPosixOnly(inc_str)) continue;
            var base = cincludeHeaderBase(inc_str);
            if (cincludeProvidesNamedHeader(base, required_header)) return true;
        }
        var ei: usize = @intCast(usize, m.imports_start) + @intCast(usize, m.import_count);
        var si: usize = @intCast(usize, m.imports_start);
        while (si < ei) : (si += @intCast(usize, 1)) {
            var dep = emitter.module_reg.import_edges_items[si];
            if (dep < n and seen[@intCast(usize, dep)] == @intCast(u8, 0)) {
                seen[@intCast(usize, dep)] = @intCast(u8, 1);
                if (sp < @intCast(usize, 256)) {
                    stack[sp] = dep;
                    sp += @intCast(usize, 1);
                }
            }
        }
    }
    return false;
}

fn externCallIsVariadic(emitter: *C89Emitter, fn_type_id: u32) bool {
    if (fn_type_id == @intCast(u32, 0xFFFFFFFF) or fn_type_id >= @intCast(u32, emitter.registry.types_len)) return false;
    var fty = emitter.registry.types_items[@intCast(usize, fn_type_id)];
    if (fty.kind != type_mod.TypeKind.fn_type) return false;
    var fp = emitter.registry.fn_items[@intCast(usize, fty.payload_idx)];
    return (fp.flags_packed & type_mod.FN_FLAG_VARIADIC) != @intCast(u8, 0);
}

fn u32ListContains(list: []const u32, v: u32) bool {
    var i: usize = @intCast(usize, 0);
    while (i < list.len) : (i += @intCast(usize, 1)) {
        if (list[i] == v) return true;
    }
    return false;
}

// Multi-file only: declare every extern function this module CALLS in its own
// .c (never in the shared header, which other TUs pull in alongside libc
// headers, where an old-style `void* fopen()` would conflict with <stdio.h>'s
// `FILE* fopen(...)`). Calls may target an extern owned by another module
// (pal.zig calls extern_c.write), so the usage scan reads call sites, not the
// module's own declarations. A module that carries @cInclude relies on its
// platform headers and is skipped entirely.
fn emitModuleExternDecls(emitter: *C89Emitter, module_id: u32) void {
    if (moduleClosureHasCIncludes(emitter, module_id)) return;
    // Variadic externs already have a full prototype in the module header.
    // Collect their names BEFORE the per-function scan: `faultIn` returns
    // slices into one shared spill arena, so it must not be called while a
    // previously read function is still being traversed.
    var var_names: [128]u32 = undefined;
    var var_n: usize = @intCast(usize, 0);
    var vi: usize = @intCast(usize, 0);
    while (vi < emitter.fn_slots_len) : (vi += @intCast(usize, 1)) {
        var vf = faultIn(emitter, vi);
        if (vf.is_extern != @intCast(u8, 0) and vf.is_variadic != @intCast(u8, 0)) {
            if (var_n < @intCast(usize, 128)) {
                var_names[var_n] = vf.name_id;
                var_n += @intCast(usize, 1);
            }
        }
    }
    var i: usize = @intCast(usize, 0);
    while (i < emitter.fn_slots_len) : (i += @intCast(usize, 1)) {
        var f = faultIn(emitter, i);
        if (f.module_id != module_id) continue;
        var bi: usize = @intCast(usize, 0);
        while (bi < f.blocks.len) : (bi += @intCast(usize, 1)) {
            var bb = &f.blocks.items[bi];
            var ii: usize = @intCast(usize, 0);
            while (ii < bb.insts.len) : (ii += @intCast(usize, 1)) {
                var inst = bb.insts.items[ii];
                switch (inst) {
                    .call_direct => |slot| {
                        var cd = lir_mod.lirSideGetCallDirect(&f, slot);
                        if (cd.is_extern != @intCast(u8, 0) and !externCallIsVariadic(emitter, cd.fn_type_id) and !u32ListContains(var_names[0..var_n], cd.name_id)) {
                            emitExternDeclFor(emitter, cd.name_id, cd.return_type, cd.call_conv);
                        }
                    },
                    .tail_call => |slot| {
                        var tc = lir_mod.lirSideGetTailCall(&f, slot);
                        if (tc.is_extern != @intCast(u8, 0) and tc.is_indirect == @intCast(u8, 0) and !externCallIsVariadic(emitter, tc.fn_type_id) and !u32ListContains(var_names[0..var_n], tc.callee)) {
                            emitExternDeclFor(emitter, tc.callee, tc.return_type, tc.call_conv);
                        }
                    },
                    else => {},
                }
            }
        }
    }
}

fn faultIn(emitter: *C89Emitter, idx: usize) LirFunction {
    return lir_stream_mod.lirStreamReadFunction(emitter.spill, emitter.fn_slots[emitter.fn_slots_start + idx], emitter.spill_arena);
}

// P3-M1: async synthesis does not pass through emitInst, so step/driver
// functions have no stored per-inst spans. Attribute every inst in such a
// function to the suspending function's declaration line (spec §7.3 caveat).
fn debugFillFnSpans(emitter: *C89Emitter, func: *LirFunction, span: u32) void {
    var count: usize = @intCast(usize, 0);
    var bi: usize = @intCast(usize, 0);
    while (bi < func.blocks.len) : (bi += @intCast(usize, 1)) {
        count += func.blocks.items[bi].insts.len;
    }
    if (count == @intCast(usize, 0)) return;
    var raw = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, @sizeOf(lir_mod.DebugSpanEntry)) * count, @intCast(usize, 4)) catch unreachable;
    var spans = @ptrCast([*]lir_mod.DebugSpanEntry, raw);
    var n: usize = @intCast(usize, 0);
    bi = @intCast(usize, 0);
    while (bi < func.blocks.len) : (bi += @intCast(usize, 1)) {
        var ii: usize = @intCast(usize, 0);
        while (ii < func.blocks.items[bi].insts.len) : (ii += @intCast(usize, 1)) {
            spans[n] = lir_mod.DebugSpanEntry{ .bb = @intCast(u32, bi), .inst = @intCast(u32, ii), .span_start = span };
            n += @intCast(usize, 1);
        }
    }
    emitter.dbg_spans = spans;
    emitter.dbg_spans_len = n;
}

// P3-M1: fault in exactly one function's span side table (emitter.alloc is
// reset per function by the emit driver). Off when `debug_map` is null.
fn debugLoadFnSpans(emitter: *C89Emitter, slot: lir_mod.LirSlot, module_id: u32, func: *LirFunction) void {
    emitter.dbg_spans_len = @intCast(usize, 0);
    emitter.dbg_fn_span = @intCast(u32, 0);
    if (emitter.debug_map == null or emitter.debug_store == null) return;
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    if (@intCast(usize, module_id) < mods.len) {
        emitter.dbg_src_file_id = mods[@intCast(usize, module_id)].source_file_id;
        emitter.dbg_src_len = @intCast(u32, sm_mod.sourceManagerGetSourceContent(emitter.diag.source_manager, emitter.dbg_src_file_id).len);
    }
    var got: u8 = @intCast(u8, 0);
    if (emitter.debug_store) |dbg_store| {
        var rec_opt = debug_map.debugSpanStoreLookup(dbg_store, slot.disk_offset);
        if (rec_opt) |rec| {
            if (rec.count != @intCast(u32, 0)) {
                var count = @intCast(usize, rec.count);
                var raw = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, @sizeOf(lir_mod.DebugSpanEntry)) * count, @intCast(usize, 4)) catch unreachable;
                emitter.dbg_spans = @ptrCast([*]lir_mod.DebugSpanEntry, raw);
                emitter.dbg_spans_len = count;
                debug_map.debugSpanStoreRead(dbg_store, rec, emitter.dbg_spans[0..count]);
                got = @intCast(u8, 1);
            }
        }
    }
    // Function declaration span (used by async synthetic fallback and by
    // hoisted declarations whose owning inst has no usable source span).
    // `__Z98Step_<f>` strips to `<f>`; a driver keeps the original name.
    if (emitter.debug_symbols) |syms| {
        var fname = interner_mod.stringInternerGet(emitter.interner, func.name_id);
        var prefix: []const u8 = "__Z98Step_";
        var src_name = fname;
        if (fname.len >= prefix.len) {
            var same: u8 = @intCast(u8, 1);
            var pi: usize = @intCast(usize, 0);
            while (pi < prefix.len) : (pi += @intCast(usize, 1)) {
                if (fname[pi] != prefix[pi]) { same = @intCast(u8, 0); break; }
            }
            if (same != @intCast(u8, 0)) src_name = fname[prefix.len..fname.len];
        }
        if (debug_map.debugSymbolFindFn(syms, module_id, src_name, emitter.interner)) |sym| {
            emitter.dbg_fn_span = sym.decl_span;
            if (got == @intCast(u8, 0) and sym.decl_span != @intCast(u32, 0)) debugFillFnSpans(emitter, func, sym.decl_span);
        }
    }
}

// P3-M1: add one output-line run (line_before+1 .. writer.line) mapped to the
// Z98 source line of `span`. Shared by the inst hook and hoisted declarations.
fn debugMapAddSpanRun(emitter: *C89Emitter, span: u32, line_before: u32) void {
    if (emitter.debug_map == null) return;
    if (span == @intCast(u32, 0)) return;
    if (span >= emitter.dbg_src_len) return;
    if (emitter.writer.line <= line_before) return;
    var loc = sm_mod.sourceManagerGetLocation(emitter.diag.source_manager, emitter.dbg_src_file_id, span);
    if (loc.line == @intCast(u32, 0)) return;
    var line_count = emitter.writer.line - line_before;
    if (emitter.debug_map) |dbg_writer| {
        debug_map.debugMapWriterAddRun(dbg_writer, loc.line, line_before + @intCast(u32, 1), line_count);
    }
}

// P3-M1: after one inst is emitted, add its (possibly multi-line) run to the
// active `.lines` group. RLE is in the writer; DCE/nest skips never reach
// emitInst, so they produce no row (spec §7.3).
fn debugMapEmitInst(emitter: *C89Emitter, bb: usize, ii: usize, line_before: u32) void {
    if (emitter.debug_map == null) return;
    if (emitter.dbg_spans_len == @intCast(usize, 0)) return;
    var span = debug_map.debugSpanLookup(emitter.dbg_spans[0..emitter.dbg_spans_len], @intCast(u32, bb), @intCast(u32, ii));
    debugMapAddSpanRun(emitter, span, line_before);
}

// P3-M1: the temp a LIR inst defines (0xFFFFFFFF when it defines none).
// Mirrors `dceResultPos`'s extra set plus the shared-result arms and the
// side-table calls, so hoisted declarations find their owning inst's span.
fn debugInstDefTemp(inst: lir_mod.LirInst, lir_fn: *LirFunction) u32 {
    switch (inst) {
        .decl_temp => |d| { return d.temp; },
        .decl_local => |d| { return d.temp; },
        .call => |c| { return c.result; },
        .call_direct => |slot| { return lir_mod.lirSideGetCallDirect(lir_fn, slot).result; },
        .tail_call => |slot| { return lir_mod.lirSideGetTailCall(lir_fn, slot).result; },
        .int_cast_checked => |c| { return c.result; },
        .width_wrap => |w| { return w.result; },
        .add_with_overflow => |o| { return o.result; },
        .sub_with_overflow => |o| { return o.result; },
        .mul_with_overflow => |o| { return o.result; },
        .shl_with_overflow => |o| { return o.result; },
        .neg_with_overflow => |o| { return o.result; },
        .overflow_flag => |o| { return o.result; },
        .va_arg => |va| { return va.result; },
        else => { return instSharedResultTemp(inst); },
    }
}

fn moduleHasVaInsts(emitter: *C89Emitter) u8 {
    var vi: usize = @intCast(usize, 0);
    while (vi < emitter.fn_slots_len) : (vi += @intCast(usize, 1)) {
        var vf = faultIn(emitter, vi);
        var vbi: usize = @intCast(usize, 0);
        while (vbi < vf.blocks.len) : (vbi += @intCast(usize, 1)) {
            var vbb = &vf.blocks.items[vbi];
            var vii: usize = @intCast(usize, 0);
            while (vii < vbb.insts.len) : (vii += @intCast(usize, 1)) {
                switch (vbb.insts.items[vii]) {
                    .va_start => return @intCast(u8, 1),
                    .va_arg => return @intCast(u8, 1),
                    .va_end => return @intCast(u8, 1),
                    .load_bitfield => {},
                    .store_bitfield => {},
                    else => {},
                }
            }
        }
    }
    return @intCast(u8, 0);
}

fn emitStdargInclude(emitter: *C89Emitter) void {
    if (moduleHasVaInsts(emitter) != @intCast(u8, 0)) {
        var va_inc: []const u8 = "#include <stdarg.h>\n";
        bufferedWriterWrite(&emitter.writer, va_inc);
    }
}

fn moduleHasStdoutFamily(emitter: *C89Emitter) u8 {
    var vi: usize = @intCast(usize, 0);
    while (vi < emitter.fn_slots_len) : (vi += @intCast(usize, 1)) {
        var vf = faultIn(emitter, vi);
        var vbi: usize = @intCast(usize, 0);
        while (vbi < vf.blocks.len) : (vbi += @intCast(usize, 1)) {
            var vbb = &vf.blocks.items[vbi];
            var vii: usize = @intCast(usize, 0);
            while (vii < vbb.insts.len) : (vii += @intCast(usize, 1)) {
                switch (vbb.insts.items[vii]) {
                    .builtin_put_char => return @intCast(u8, 1),
                    .builtin_stdout_write => return @intCast(u8, 1),
                    .builtin_stderr_write => return @intCast(u8, 1),
                    .builtin_get_char => return @intCast(u8, 1),
                    .load_bitfield => {},
                    .store_bitfield => {},
                    else => {},
                }
            }
        }
    }
    return @intCast(u8, 0);
}

fn moduleHasExitBuiltin(emitter: *C89Emitter) u8 {
    var vi: usize = @intCast(usize, 0);
    while (vi < emitter.fn_slots_len) : (vi += @intCast(usize, 1)) {
        var vf = faultIn(emitter, vi);
        var vbi: usize = @intCast(usize, 0);
        while (vbi < vf.blocks.len) : (vbi += @intCast(usize, 1)) {
            var vbb = &vf.blocks.items[vbi];
            var vii: usize = @intCast(usize, 0);
            while (vii < vbb.insts.len) : (vii += @intCast(usize, 1)) {
                switch (vbb.insts.items[vii]) {
                    .builtin_exit => return @intCast(u8, 1),
                    .load_bitfield => {},
                    .store_bitfield => {},
                    else => {},
                }
            }
        }
    }
    return @intCast(u8, 0);
}

fn moduleHasSleepBuiltin(emitter: *C89Emitter) u8 {
    var vi: usize = @intCast(usize, 0);
    while (vi < emitter.fn_slots_len) : (vi += @intCast(usize, 1)) {
        var vf = faultIn(emitter, vi);
        var vbi: usize = @intCast(usize, 0);
        while (vbi < vf.blocks.len) : (vbi += @intCast(usize, 1)) {
            var vbb = &vf.blocks.items[vbi];
            var vii: usize = @intCast(usize, 0);
            while (vii < vbb.insts.len) : (vii += @intCast(usize, 1)) {
                switch (vbb.insts.items[vii]) {
                    .builtin_sleep_ms => return @intCast(u8, 1),
                    .load_bitfield => {},
                    .store_bitfield => {},
                    else => {},
                }
            }
        }
    }
    return @intCast(u8, 0);
}

fn moduleHasConsoleBuiltin(emitter: *C89Emitter) u8 {
    var vi: usize = @intCast(usize, 0);
    while (vi < emitter.fn_slots_len) : (vi += @intCast(usize, 1)) {
        var vf = faultIn(emitter, vi);
        var vbi: usize = @intCast(usize, 0);
        while (vbi < vf.blocks.len) : (vbi += @intCast(usize, 1)) {
            var vbb = &vf.blocks.items[vbi];
            var vii: usize = @intCast(usize, 0);
            while (vii < vbb.insts.len) : (vii += @intCast(usize, 1)) {
                switch (vbb.insts.items[vii]) {
                    .builtin_console_clear => return @intCast(u8, 1),
                    .builtin_console_gotoxy => return @intCast(u8, 1),
                    .builtin_console_set_color => return @intCast(u8, 1),
                    .load_bitfield => {},
                    .store_bitfield => {},
                    else => {},
                }
            }
        }
    }
    return @intCast(u8, 0);
}

fn emitBuiltinIncludes(emitter: *C89Emitter) void {
    if (moduleHasStdoutFamily(emitter) != @intCast(u8, 0)) {
        var pal_decls: []const u8 = "extern void pal_print_stdout();\nextern void pal_print_stderr();\nextern int pal_putchar();\nextern int pal_getchar();\n";
        bufferedWriterWrite(&emitter.writer, pal_decls);
    }
    if (moduleHasExitBuiltin(emitter) != @intCast(u8, 0)) {
        var stdlib_inc: []const u8 = "#include <stdlib.h>\n";
        bufferedWriterWrite(&emitter.writer, stdlib_inc);
    }
    if (moduleHasSleepBuiltin(emitter) != @intCast(u8, 0)) {
        // `usleep` is hidden by glibc under strict -std=c89 (no _DEFAULT_SOURCE
        // feature request); declare the C89 external form so the emitted
        // @sleepMs call is not an implicit declaration. The old-style form is
        // compatible with the header prototype when a build opts into POSIX.
        var swin: []const u8 = "#ifdef _WIN32\n#include <windows.h>\n#else\n#include <unistd.h>\nextern int usleep();\n#endif\n";
        bufferedWriterWrite(&emitter.writer, swin);
    }
    if (moduleHasConsoleBuiltin(emitter) != @intCast(u8, 0)) {
        var cwin: []const u8 = "#ifdef _WIN32\n#ifndef WINVER\n#define WINVER 0x0410\n#endif\n#ifndef _WIN32_WINDOWS\n#define _WIN32_WINDOWS 0x0410\n#endif\n#ifndef _WIN32_WINNT\n#define _WIN32_WINNT 0x0400\n#endif\n#ifndef NTDDI_VERSION\n#define NTDDI_VERSION 0x04000000\n#endif\n#ifndef WIN32_LEAN_AND_MEAN\n#define WIN32_LEAN_AND_MEAN\n#endif\n#include <windows.h>\n#else\n#include <stdio.h>\n#endif\nextern void std_print_len(const char* s, unsigned int len);\n";
        bufferedWriterWrite(&emitter.writer, cwin);
    }

}

fn emitModuleHeader(emitter: *C89Emitter, name: []const u8, c_includes: []u32) void {
    var s1: []const u8 = "/* Module: ";
    bufferedWriterWrite(&emitter.writer, s1);
    bufferedWriterWrite(&emitter.writer, name);
    var s2: []const u8 = " */\n#include \"zig_compat.h\"\n#include \"zig_special_types.h\"\n";
    bufferedWriterWrite(&emitter.writer, s2);
    emitStdargInclude(emitter);
    emitBuiltinIncludes(emitter);
    var ci: usize = @intCast(usize, 0);
    while (ci < c_includes.len) : (ci += @intCast(usize, 1)) {
        var inc_id = c_includes[ci];
        var inc_str = interner_mod.stringInternerGet(emitter.interner, inc_id);
        if (emitter.module_reg.target_is_windows and cinclude.cincludeIsPosixOnly(inc_str)) continue;
        var is1: []const u8 = "#include ";
        bufferedWriterWrite(&emitter.writer, is1);
        if (inc_str.len > @intCast(usize, 0)) {
            if (inc_str.ptr[0] == @intCast(u8, '<')) {
                bufferedWriterWrite(&emitter.writer, inc_str);
            } else {
                var qs: []const u8 = "\"";
                bufferedWriterWrite(&emitter.writer, qs);
                bufferedWriterWrite(&emitter.writer, inc_str);
                bufferedWriterWrite(&emitter.writer, qs);
            }
        }
        var inl: []const u8 = "\n";
        bufferedWriterWrite(&emitter.writer, inl);
    }
    var s3: []const u8 = "\n/* Forward declarations */\n";
    bufferedWriterWrite(&emitter.writer, s3);
    var i: usize = @intCast(usize, 0);
    while (i < emitter.fn_slots_len) : (i += @intCast(usize, 1)) {
        var f = faultIn(emitter, i);
        if ((f.is_extern & @intCast(u8, 1)) == @intCast(u8, 0) or f.is_variadic != @intCast(u8, 0)) {
            emitFunctionForwardDecl(emitter, f);
        }
    }
    var nl: []const u8 = "\n";
    bufferedWriterWrite(&emitter.writer, nl);
}

fn emitModuleFooter(emitter: *C89Emitter) void {
    var s: []const u8 = "/* EOF */\n";
    bufferedWriterWrite(&emitter.writer, s);
}

pub fn moduleQualifiedName(emitter: *C89Emitter, module_id: u32) []const u8 {
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    var path_str = interner_mod.stringInternerGet(emitter.interner, mods[@intCast(usize, module_id)].path_id);
    return nm_mod.nameManglerMintModuleStem(emitter.mangler, path_str);
}

// M2 T1C-F: render a constant-init tree node as a C89 constant initializer.
// The walk is type-directed (the tree's agg children follow the C-visible
// field order the evaluator stamped). Depth-bounded; a missing/degenerate
// shape degrades to `0`, never a wrong value (the tree is only built for
// shapes the evaluator proved representable).
fn emitConstInitIntLit(emitter: *C89Emitter, pattern: u64, type_id: u32) void {
    var ctype = getCTypeName(emitter.registry, emitter.mangler, type_id);
    var lp: []const u8 = "(";
    bufferedWriterWrite(&emitter.writer, lp);
    bufferedWriterWrite(&emitter.writer, ctype);
    var rp: []const u8 = ")(";
    bufferedWriterWrite(&emitter.writer, rp);
    writeIntConstRvalue(emitter, pattern, type_id, "");
    var rp2: []const u8 = ")";
    bufferedWriterWrite(&emitter.writer, rp2);
}

fn emitConstInitFloatLit(emitter: *C89Emitter, bits: u64, type_id: u32) void {
    var ctype = getCTypeName(emitter.registry, emitter.mangler, type_id);
    var lp: []const u8 = "(";
    bufferedWriterWrite(&emitter.writer, lp);
    bufferedWriterWrite(&emitter.writer, ctype);
    var rp: []const u8 = ")(";
    bufferedWriterWrite(&emitter.writer, rp);
    var buf: [64]u8 = undefined;
    // Z98 @bitCast is integer-only; transport the f64 bit pattern.
    var bits_local: u64 = bits;
    var fbp: *f64 = @ptrCast(*f64, &bits_local);
    var fb = format_mod.formatF64(fbp.*, buf[0..], 64);
    bufferedWriterWrite(&emitter.writer, fb);
    var rp2: []const u8 = ")";
    bufferedWriterWrite(&emitter.writer, rp2);
}

fn emitConstInitGlobalName(emitter: *C89Emitter, name_id: u32, module_id: u32, type_id: u32) []const u8 {
    var gmid = nm_mod.nameManglerMangleGlobal(emitter.mangler, emitter.registry, name_id, module_id, type_id);
    return interner_mod.stringInternerGet(emitter.interner, gmid);
}

fn emitConstInitFnName(emitter: *C89Emitter, name_id: u32, module_id: u32) []const u8 {
    if (constInitHasExternDefinition(emitter, name_id, module_id)) {
        return interner_mod.stringInternerGet(emitter.interner, name_id);
    }
    if (constInitHasVisibleExternDeclaration(emitter, name_id, module_id)) {
        return interner_mod.stringInternerGet(emitter.interner, name_id);
    }
    var fmid = nm_mod.nameManglerMangle(emitter.mangler, name_id, @intCast(u8, 0), module_id);
    return interner_mod.stringInternerGet(emitter.interner, fmid);
}

fn constInitTypeKind(emitter: *C89Emitter, type_id: u32) u32 {
    if (type_id == @intCast(u32, 0) or @intCast(usize, type_id) >= emitter.registry.types_len) {
        return @intCast(u32, @enumToInt(type_mod.TypeKind.none_sentinel));
    }
    return @intCast(u32, @enumToInt(emitter.registry.types_items[@intCast(usize, type_id)].kind));
}

fn constInitU8ish(emitter: *C89Emitter, elem: u32) bool {
    if (elem == type_mod.TYPE_U8 or elem == type_mod.TYPE_C_CHAR) return true;
    return constInitTypeKind(emitter, elem) == @intCast(u32, @enumToInt(type_mod.TypeKind.u8_type));
}

fn emitConstInitZero(emitter: *C89Emitter, type_id: u32) void {
    var tk = constInitTypeKind(emitter, type_id);
    var aggish: u8 = @intCast(u8, 0);
    if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.array_type)) or
        tk == @intCast(u32, @enumToInt(type_mod.TypeKind.struct_type)) or
        tk == @intCast(u32, @enumToInt(type_mod.TypeKind.tuple_type)) or
        tk == @intCast(u32, @enumToInt(type_mod.TypeKind.union_type)) or
        tk == @intCast(u32, @enumToInt(type_mod.TypeKind.tagged_union_type)) or
        tk == @intCast(u32, @enumToInt(type_mod.TypeKind.optional_type)) or
        tk == @intCast(u32, @enumToInt(type_mod.TypeKind.error_union_type)) or
        tk == @intCast(u32, @enumToInt(type_mod.TypeKind.slice_type)))
    {
        aggish = @intCast(u8, 1);
    }
    if (aggish != @intCast(u8, 0)) {
        var z1: []const u8 = "{ 0 }";
        bufferedWriterWrite(&emitter.writer, z1);
    } else {
        var z2: []const u8 = "0";
        bufferedWriterWrite(&emitter.writer, z2);
    }
}

fn emitConstInitValue(emitter: *C89Emitter, node_idx: u32, type_id: u32, depth: u32) void {
    if (depth > @intCast(u32, 24)) {
        var z0: []const u8 = "0";
        bufferedWriterWrite(&emitter.writer, z0);
        return;
    }
    var nd = const_init_eval.constInitNodeAt(emitter.const_inits, node_idx);
    var tk = constInitTypeKind(emitter, type_id);
    if (nd.kind == const_init_eval.CIE_AGG) {
        emitConstInitAgg(emitter, node_idx, type_id, depth);
        return;
    }
    if (nd.kind == const_init_eval.CIE_ZERO) {
        emitConstInitZero(emitter, type_id);
        return;
    }
    if (nd.kind == const_init_eval.CIE_INT or nd.kind == const_init_eval.CIE_CHAR) {
        var lit_ty: u32 = type_id;
        var ok_ty: u8 = @intCast(u8, 0);
        if (lit_ty != @intCast(u32, 0) and @intCast(usize, lit_ty) < emitter.registry.types_len) {
            var ltk = constInitTypeKind(emitter, lit_ty);
            if (ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.i8_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.i16_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.i32_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.i64_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.u8_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.u16_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.u32_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.u64_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.isize_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.usize_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.c_char_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.bool_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.enum_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.arb_uint_type)) or
                ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.arb_int_type)))
            {
                if (emitter.registry.types_items[@intCast(usize, lit_ty)].size != @intCast(u32, 0) or
                    ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.arb_uint_type)) or
                    ltk == @intCast(u32, @enumToInt(type_mod.TypeKind.arb_int_type)))
                {
                    ok_ty = @intCast(u8, 1);
                }
            }
        }
        if (ok_ty == @intCast(u8, 0)) {
            lit_ty = type_mod.TYPE_U32;
            if ((nd.b & @intCast(u32, 1)) != @intCast(u32, 0)) { lit_ty = type_mod.TYPE_I64; }
            else if (nd.a > @intCast(u64, 4294967295)) { lit_ty = type_mod.TYPE_U64; }
        }
        emitConstInitIntLit(emitter, nd.a, lit_ty);
        return;
    }
    if (nd.kind == const_init_eval.CIE_BOOL) {
        if (nd.a != @intCast(u64, 0)) {
            var b1: []const u8 = "1";
            bufferedWriterWrite(&emitter.writer, b1);
        } else {
            var b0: []const u8 = "0";
            bufferedWriterWrite(&emitter.writer, b0);
        }
        return;
    }
    if (nd.kind == const_init_eval.CIE_FLOAT) {
        var fty: u32 = type_id;
        if (constInitTypeKind(emitter, fty) != @intCast(u32, @enumToInt(type_mod.TypeKind.f32_type)) and
            constInitTypeKind(emitter, fty) != @intCast(u32, @enumToInt(type_mod.TypeKind.f64_type)))
        {
            fty = type_mod.TYPE_F64;
        }
        emitConstInitFloatLit(emitter, nd.a, fty);
        return;
    }
    if (nd.kind == const_init_eval.CIE_STRING) {
        var str = interner_mod.stringInternerGet(emitter.interner, @intCast(u32, nd.a));
        if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.array_type)) and
            constInitU8ish(emitter, emitter.registry.array_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, type_id)].payload_idx)].elem))
        {
            // S12: `[N]u8 = "…"` string-initializes the char array.
            emitCStringLiteral(&emitter.writer, str);
            return;
        }
        if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.slice_type))) {
            var spty = emitter.registry.types_items[@intCast(usize, type_id)];
            var spelem = emitter.registry.slice_items[@intCast(usize, spty.payload_idx)].elem;
            var spc = getCTypeName(emitter.registry, emitter.mangler, spelem);
            var s0: []const u8 = "{ (";
            bufferedWriterWrite(&emitter.writer, s0);
            bufferedWriterWrite(&emitter.writer, spc);
            var s1: []const u8 = "*)";
            bufferedWriterWrite(&emitter.writer, s1);
            emitCStringLiteral(&emitter.writer, str);
            var s2: []const u8 = ", ";
            bufferedWriterWrite(&emitter.writer, s2);
            var ib: [16]u8 = undefined;
            var il = itoa_mod.itoa(@intCast(u32, str.len), ib[0..]);
            var istart: usize = @intCast(usize, 15) - @intCast(usize, il);
            bufferedWriterWrite(&emitter.writer, ib[istart..@intCast(usize, 15)]);
            var s3: []const u8 = " }";
            bufferedWriterWrite(&emitter.writer, s3);
            return;
        }
        if (tk != @intCast(u32, @enumToInt(type_mod.TypeKind.none_sentinel))) {
            var pct = getCTypeName(emitter.registry, emitter.mangler, type_id);
            var p0: []const u8 = "(";
            bufferedWriterWrite(&emitter.writer, p0);
            bufferedWriterWrite(&emitter.writer, pct);
            var p1: []const u8 = ")";
            bufferedWriterWrite(&emitter.writer, p1);
        }
        emitCStringLiteral(&emitter.writer, str);
        return;
    }
    if (nd.kind == const_init_eval.CIE_GLOBAL) {
        var gname = emitConstInitGlobalName(emitter, @intCast(u32, nd.a), nd.b, nd.c);
        if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.slice_type))) {
            var gty2 = emitter.registry.types_items[@intCast(usize, type_id)];
            var gelem = emitter.registry.slice_items[@intCast(usize, gty2.payload_idx)].elem;
            var gc2 = getCTypeName(emitter.registry, emitter.mangler, gelem);
            var g0: []const u8 = "{ (";
            bufferedWriterWrite(&emitter.writer, g0);
            bufferedWriterWrite(&emitter.writer, gc2);
            var g1: []const u8 = "*)";
            bufferedWriterWrite(&emitter.writer, g1);
            bufferedWriterWrite(&emitter.writer, gname);
            var g2: []const u8 = ", ";
            bufferedWriterWrite(&emitter.writer, g2);
            var glen: u32 = @intCast(u32, 0);
            if (nd.c != @intCast(u32, 0) and @intCast(usize, nd.c) < emitter.registry.types_len) {
                if (constInitTypeKind(emitter, nd.c) == @intCast(u32, @enumToInt(type_mod.TypeKind.array_type))) {
                    glen = emitter.registry.array_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, nd.c)].payload_idx)].length;
                }
            }
            var ib2: [16]u8 = undefined;
            var il2 = itoa_mod.itoa(glen, ib2[0..]);
            var istart2: usize = @intCast(usize, 15) - @intCast(usize, il2);
            bufferedWriterWrite(&emitter.writer, ib2[istart2..@intCast(usize, 15)]);
            var g3: []const u8 = " }";
            bufferedWriterWrite(&emitter.writer, g3);
            return;
        }
        if (tk != @intCast(u32, @enumToInt(type_mod.TypeKind.none_sentinel))) {
            var gct = getCTypeName(emitter.registry, emitter.mangler, type_id);
            var q0: []const u8 = "(";
            bufferedWriterWrite(&emitter.writer, q0);
            bufferedWriterWrite(&emitter.writer, gct);
            var q1: []const u8 = ")";
            bufferedWriterWrite(&emitter.writer, q1);
        }
        bufferedWriterWrite(&emitter.writer, gname);
        return;
    }
    if (nd.kind == const_init_eval.CIE_FN) {
        var fname = emitConstInitFnName(emitter, @intCast(u32, nd.a), nd.b);
        if (tk != @intCast(u32, @enumToInt(type_mod.TypeKind.none_sentinel))) {
            var fct = getCTypeName(emitter.registry, emitter.mangler, type_id);
            var f0: []const u8 = "(";
            bufferedWriterWrite(&emitter.writer, f0);
            bufferedWriterWrite(&emitter.writer, fct);
            var f1: []const u8 = ")";
            bufferedWriterWrite(&emitter.writer, f1);
        }
        bufferedWriterWrite(&emitter.writer, fname);
        return;
    }
    var zf: []const u8 = "0";
    bufferedWriterWrite(&emitter.writer, zf);
}

fn emitConstInitAgg(emitter: *C89Emitter, node_idx: u32, type_id: u32, depth: u32) void {
    var nd = const_init_eval.constInitNodeAt(emitter.const_inits, node_idx);
    var tk = constInitTypeKind(emitter, type_id);
    var ob: []const u8 = "{ ";
    bufferedWriterWrite(&emitter.writer, ob);
    var i: u32 = @intCast(u32, 0);
    if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.array_type))) {
        var ap = emitter.registry.array_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, type_id)].payload_idx)];
        if (ap.length == @intCast(u32, 0) and nd.child_count == @intCast(u32, 0)) {
            emitConstInitZero(emitter, ap.elem);
        } else {
            while (i < nd.child_count) : (i += @intCast(u32, 1)) {
                if (i != @intCast(u32, 0)) { var cm: []const u8 = ", "; bufferedWriterWrite(&emitter.writer, cm); }
                emitConstInitValue(emitter, const_init_eval.constInitChildAt(emitter.const_inits, node_idx, i), ap.elem, depth + @intCast(u32, 1));
            }
        }
    } else if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.struct_type))) {
        var sp = emitter.registry.st_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, type_id)].payload_idx)];
        var fs: usize = @intCast(usize, sp.fields_start);
        var fc: usize = @intCast(usize, sp.fields_count);
        var vi: u32 = @intCast(u32, 0);
        var fi: usize = @intCast(usize, 0);
        while (fi < fc and vi < nd.child_count) : (fi += @intCast(usize, 1)) {
            if (emitter.registry.fe_items[fs + fi].type_id == type_mod.TYPE_VOID) continue;
            if (vi != @intCast(u32, 0)) { var cm2: []const u8 = ", "; bufferedWriterWrite(&emitter.writer, cm2); }
            emitConstInitValue(emitter, const_init_eval.constInitChildAt(emitter.const_inits, node_idx, vi), emitter.registry.fe_items[fs + fi].type_id, depth + @intCast(u32, 1));
            vi += @intCast(u32, 1);
        }
    } else if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.tuple_type))) {
        var tpu = emitter.registry.tup_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, type_id)].payload_idx)];
        while (i < nd.child_count) : (i += @intCast(u32, 1)) {
            if (i != @intCast(u32, 0)) { var cm3: []const u8 = ", "; bufferedWriterWrite(&emitter.writer, cm3); }
            var et = emitter.registry.xt_items[@intCast(usize, tpu.elems_start) + @intCast(usize, i)];
            emitConstInitValue(emitter, const_init_eval.constInitChildAt(emitter.const_inits, node_idx, i), et, depth + @intCast(u32, 1));
        }
    } else if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.union_type))) {
        // first non-void member (the evaluator's STOP-1 boundary)
        var up = emitter.registry.un_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, type_id)].payload_idx)];
        var ufs: usize = @intCast(usize, up.fields_start);
        var ufc: usize = @intCast(usize, up.fields_count);
        var uj: usize = @intCast(usize, 0);
        while (uj < ufc) : (uj += @intCast(usize, 1)) {
            if (emitter.registry.fe_items[ufs + uj].type_id != type_mod.TYPE_VOID) {
                if (nd.child_count > @intCast(u32, 0)) {
                    emitConstInitValue(emitter, const_init_eval.constInitChildAt(emitter.const_inits, node_idx, @intCast(u32, 0)), emitter.registry.fe_items[ufs + uj].type_id, depth + @intCast(u32, 1));
                }
                break;
            }
        }
    } else if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.tagged_union_type))) {
        // `{ tag, { 0 } }` — empty-payload form (D1)
        var tpu2 = emitter.registry.tu_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, type_id)].payload_idx)];
        if (nd.child_count > @intCast(u32, 0)) {
            emitConstInitValue(emitter, const_init_eval.constInitChildAt(emitter.const_inits, node_idx, @intCast(u32, 0)), tpu2.tag_type, depth + @intCast(u32, 1));
        }
        var tp1: []const u8 = ", { ";
        bufferedWriterWrite(&emitter.writer, tp1);
        if (nd.child_count > @intCast(u32, 1)) {
            emitConstInitValue(emitter, const_init_eval.constInitChildAt(emitter.const_inits, node_idx, @intCast(u32, 1)), type_mod.TYPE_U8, depth + @intCast(u32, 1));
        } else {
            var tp0: []const u8 = "0";
            bufferedWriterWrite(&emitter.writer, tp0);
        }
        var tp2: []const u8 = " }";
        bufferedWriterWrite(&emitter.writer, tp2);
    } else if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.optional_type))) {
        var op = emitter.registry.opt_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, type_id)].payload_idx)];
        if (nd.child_count > @intCast(u32, 0)) {
            emitConstInitValue(emitter, const_init_eval.constInitChildAt(emitter.const_inits, node_idx, @intCast(u32, 0)), op.payload, depth + @intCast(u32, 1));
        }
        var op1: []const u8 = ", ";
        bufferedWriterWrite(&emitter.writer, op1);
        if (nd.child_count > @intCast(u32, 1)) {
            emitConstInitValue(emitter, const_init_eval.constInitChildAt(emitter.const_inits, node_idx, @intCast(u32, 1)), type_mod.TYPE_I32, depth + @intCast(u32, 1));
        } else {
            var op0: []const u8 = "0";
            bufferedWriterWrite(&emitter.writer, op0);
        }
    } else if (tk == @intCast(u32, @enumToInt(type_mod.TypeKind.error_union_type))) {
        var ep = emitter.registry.eu_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, type_id)].payload_idx)];
        var pay_void: u8 = @intCast(u8, 0);
        if (ep.payload == type_mod.TYPE_VOID or constInitTypeKind(emitter, ep.payload) == @intCast(u32, @enumToInt(type_mod.TypeKind.void_type))) {
            pay_void = @intCast(u8, 1);
        }
        if (pay_void == @intCast(u8, 0)) {
            var eu0: []const u8 = "{ ";
            bufferedWriterWrite(&emitter.writer, eu0);
        }
        if (nd.child_count > @intCast(u32, 0)) {
            var c0ty: u32 = ep.payload;
            if (pay_void != @intCast(u8, 0)) { c0ty = type_mod.TYPE_I32; }
            emitConstInitValue(emitter, const_init_eval.constInitChildAt(emitter.const_inits, node_idx, @intCast(u32, 0)), c0ty, depth + @intCast(u32, 1));
        }
        if (pay_void == @intCast(u8, 0)) {
            var eu1: []const u8 = " }";
            bufferedWriterWrite(&emitter.writer, eu1);
        }
        var eu2: []const u8 = ", ";
        bufferedWriterWrite(&emitter.writer, eu2);
        if (nd.child_count > @intCast(u32, 1)) {
            emitConstInitValue(emitter, const_init_eval.constInitChildAt(emitter.const_inits, node_idx, @intCast(u32, 1)), type_mod.TYPE_I32, depth + @intCast(u32, 1));
        } else {
            var eu3: []const u8 = "0";
            bufferedWriterWrite(&emitter.writer, eu3);
        }
    } else {
        var uz: []const u8 = "0";
        bufferedWriterWrite(&emitter.writer, uz);
    }
    var cb: []const u8 = " }";
    bufferedWriterWrite(&emitter.writer, cb);
}

// D1-4: global extern-declaration emission shared by `emitModuleHeaderFile`
// (`want_extern`=1, always module-filtered) and `emitGlobalDecls`
// (`want_extern`=0; `all`=1 emits every module's globals). The dedup set is
// `gg_set` for headers and `gd_set` for the .c body, matching the prior
// per-caller sets.
fn emitGlobalExternDecls(emitter: *C89Emitter, module_id: u32, all: u8, want_extern: u8) void {
    var seen: *U32ToU32Map = &emitter.gd_set;
    if (want_extern != @intCast(u8, 0)) { seen = &emitter.gg_set; }
    hash_mod.u32ToU32MapClear(seen);
    var gi: u32 = @intCast(u32, 0);
    while (gi < emitter.global_decls_len) : (gi += @intCast(u32, 1)) {
        var g = emitter.global_decls[@intCast(usize, gi)];
        var is_ts: u8 = @intCast(u8, 0);
        if (g.type_id < @intCast(u32, emitter.registry.types_len)) {
            var gty = emitter.registry.types_items[@intCast(usize, g.type_id)];
            if (gty.name_id != @intCast(u32, 0) and gty.name_id == g.name_id) is_ts = @intCast(u8, 1);
        }
        if (is_ts == @intCast(u8, 1)) {
            if (all == @intCast(u8, 0)) {
                var owner_mid = emitter.registry.types_items[@intCast(usize, g.type_id)].module_id;
                if (module_id != owner_mid) continue;
            }
        } else {
            if (all == @intCast(u8, 0) and g.module_id != module_id) continue;
        }
        var gmid = nm_mod.nameManglerMangleGlobal(emitter.mangler, emitter.registry, g.name_id, g.module_id, g.type_id);
        if (hash_mod.u32ToU32MapGet(seen, gmid) != null) continue;
        hash_mod.u32ToU32MapPut(seen, gmid, @intCast(u32, 1));
        var gname = interner_mod.stringInternerGet(emitter.interner, gmid);
        var gtype = getCTypeName(emitter.registry, emitter.mangler, g.type_id);
        // M2 T1C-F: constant-init rows are C89 const rodata. `const` goes
        // BEFORE the declarator name (`T const n`) so raw pointer spellings
        // get pointer-constness (probe S11 `unsigned char* const`).
        if (g.const_init != @intCast(u32, 0xFFFFFFFF)) {
            if (want_extern != @intCast(u8, 0)) {
                // header: visible consts only — a `static` definition in the
                // owner TU must not be preceded by a conflicting `extern`.
                if (g.link_visible == @intCast(u8, 0)) continue;
                bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 0));
                var cex: []const u8 = "extern ";
                bufferedWriterWrite(&emitter.writer, cex);
                bufferedWriterWrite(&emitter.writer, gtype);
                var csp: []const u8 = " const ";
                bufferedWriterWrite(&emitter.writer, csp);
                bufferedWriterWrite(&emitter.writer, gname);
                var csc: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, csc);
                continue;
            }
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 0));
            // Const-init globals use external linkage like the storage globals
            // below: a module-private Z98 const may be folded away at every use
            // site, and a `static` C definition would then be "defined but not
            // used" (-Wunused-const-variable). The mangled name already carries
            // the owning module id, so linkage stays collision-free; the header
            // still hides non-link-visible consts.
            bufferedWriterWrite(&emitter.writer, gtype);
            var csp2: []const u8 = " const ";
            bufferedWriterWrite(&emitter.writer, csp2);
            bufferedWriterWrite(&emitter.writer, gname);
            var ceq: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, ceq);
            emitConstInitValue(emitter, g.const_init, g.type_id, @intCast(u32, 0));
            var csc2: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, csc2);
            continue;
        }
        bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 0));
        if (want_extern != @intCast(u8, 0)) {
            var ex0: []const u8 = "extern ";
            bufferedWriterWrite(&emitter.writer, ex0);
        }
        bufferedWriterWrite(&emitter.writer, gtype);
        var sp: []const u8 = " ";
        bufferedWriterWrite(&emitter.writer, sp);
        bufferedWriterWrite(&emitter.writer, gname);
        var sc: []const u8 = ";\n";
        bufferedWriterWrite(&emitter.writer, sc);
    }
    var tsgi: u32 = @intCast(u32, 0);
    while (@intCast(usize, tsgi) < emitter.registry.types_len) : (tsgi += @intCast(u32, 1)) {
        if (hash_mod.u32ToU32MapGet(&emitter.ts_ref_set, tsgi) == null) continue;
        var tsty = emitter.registry.types_items[@intCast(usize, tsgi)];
        if (tsty.name_id == @intCast(u32, 0)) continue;
        if (all == @intCast(u8, 0)) {
            if (module_id != tsty.module_id) continue;
        }
        var tsgmid = nm_mod.nameManglerMangleGlobal(emitter.mangler, emitter.registry, tsty.name_id, tsty.module_id, tsgi);
        if (hash_mod.u32ToU32MapGet(seen, tsgmid) != null) continue;
        hash_mod.u32ToU32MapPut(seen, tsgmid, @intCast(u32, 1));
        var tsgname = interner_mod.stringInternerGet(emitter.interner, tsgmid);
        var tsgtype = getCTypeName(emitter.registry, emitter.mangler, tsgi);
        bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 0));
        if (want_extern != @intCast(u8, 0)) {
            var ex1: []const u8 = "extern ";
            bufferedWriterWrite(&emitter.writer, ex1);
        }
        bufferedWriterWrite(&emitter.writer, tsgtype);
        var tssp: []const u8 = " ";
        bufferedWriterWrite(&emitter.writer, tssp);
        bufferedWriterWrite(&emitter.writer, tsgname);
        var tssc: []const u8 = ";\n";
        bufferedWriterWrite(&emitter.writer, tssc);
    }
}

pub fn emitModuleHeaderFile(emitter: *C89Emitter, module_id: u32, mod_name: []const u8, c_includes: []u32, dep_mod_ids: []u32, sorted: [*]u32) void {
    var gname: [128]u8 = undefined;
    var gn: usize = @intCast(usize, 0);
    var g_i: usize = @intCast(usize, 0);
    while (g_i < mod_name.len and gn < @intCast(usize, 127)) : (g_i += @intCast(usize, 1)) {
        var c = mod_name[g_i];
        if (c >= @intCast(u8, 'a') and c <= @intCast(u8, 'z')) {
            gname[gn] = c - @intCast(u8, 'a') + @intCast(u8, 'A');
        } else if ((c >= @intCast(u8, 'A') and c <= @intCast(u8, 'Z')) or (c >= @intCast(u8, '0') and c <= @intCast(u8, '9'))) {
            gname[gn] = c;
        } else {
            gname[gn] = @intCast(u8, '_');
        }
        gn += @intCast(usize, 1);
    }
    var m0: []const u8 = "#ifndef ZIG_MODULE_"; bufferedWriterWrite(&emitter.writer, m0);
    bufferedWriterWrite(&emitter.writer, gname[0..gn]);
    var m1: []const u8 = "_H\n#define ZIG_MODULE_"; bufferedWriterWrite(&emitter.writer, m1);
    bufferedWriterWrite(&emitter.writer, gname[0..gn]);
    var m2: []const u8 = "_H\n\n"; bufferedWriterWrite(&emitter.writer, m2);
    var h0: []const u8 = "#include \"zig_compat.h\"\n#include \"zig_special_types.h\"\n";
    bufferedWriterWrite(&emitter.writer, h0);
    emitStdargInclude(emitter);
    var ci: usize = @intCast(usize, 0);
    while (ci < c_includes.len) : (ci += @intCast(usize, 1)) {
        var inc_id = c_includes[ci];
        var inc_str = interner_mod.stringInternerGet(emitter.interner, inc_id);
        if (emitter.module_reg.target_is_windows and cinclude.cincludeIsPosixOnly(inc_str)) continue;
        var is1: []const u8 = "#include ";
        bufferedWriterWrite(&emitter.writer, is1);
        if (inc_str.len > @intCast(usize, 0)) {
            if (inc_str.ptr[0] == @intCast(u8, '<')) {
                bufferedWriterWrite(&emitter.writer, inc_str);
            } else {
                var qs: []const u8 = "\"";
                bufferedWriterWrite(&emitter.writer, qs);
                bufferedWriterWrite(&emitter.writer, inc_str);
                bufferedWriterWrite(&emitter.writer, qs);
            }
        }
        var inl: []const u8 = "\n";
        bufferedWriterWrite(&emitter.writer, inl);
    }
    var di: usize = @intCast(usize, 0);
    while (di < dep_mod_ids.len) : (di += @intCast(usize, 1)) {
        var d = dep_mod_ids[di];
        if (d == module_id) continue;
        var dstem = moduleQualifiedName(emitter, d);
        var ic0: []const u8 = "#include \"";
        bufferedWriterWrite(&emitter.writer, ic0);
        bufferedWriterWrite(&emitter.writer, dstem);
        var ic1: []const u8 = ".h\"\n";
        bufferedWriterWrite(&emitter.writer, ic1);
    }
    var dn: []const u8 = "\n";
    bufferedWriterWrite(&emitter.writer, dn);
    var tsi: usize = @intCast(usize, 0);
    while (tsi < emitter.plan.typedef_order_len) : (tsi += @intCast(usize, 1)) {
        var tid = sorted[tsi];
        var ty = emitter.registry.types_items[@intCast(usize, tid)];
        if (ty.name_id == @intCast(u32, 0)) continue;
        if (ty.module_id != module_id) continue;
        if (ty.kind != TypeKind.struct_type and ty.kind != TypeKind.tagged_union_type and ty.kind != TypeKind.union_type and ty.kind != TypeKind.packed_union_type and ty.kind != TypeKind.enum_type and ty.kind != TypeKind.error_set_type) continue;
        if (hash_mod.u32ToU32MapGet(&emitter.classif.pointer_only_map, tid) == null) continue;
        if (hash_mod.u32ToU32MapGet(&emitter.classif.shared_set, tid) != null) continue;
        var cname = getCTypeName(emitter.registry, emitter.mangler, tid);
        var dedup_key = cnameDedupKey(cname);
        if (hash_mod.u32ToU32MapGet(&emitter.emitted_type_set, dedup_key)) |_| continue;
        hash_mod.u32ToU32MapPut(&emitter.emitted_type_set, dedup_key, @intCast(u32, 1));
        var g0: []const u8 = "#ifndef "; bufferedWriterWrite(&emitter.writer, g0);
        ctypeGuardWrite(&emitter.writer, ty.kind);
        bufferedWriterWrite(&emitter.writer, cname);
        var g1: []const u8 = "\n#define "; bufferedWriterWrite(&emitter.writer, g1);
        ctypeGuardWrite(&emitter.writer, ty.kind);
        bufferedWriterWrite(&emitter.writer, cname);
        var g2: []const u8 = "\n"; bufferedWriterWrite(&emitter.writer, g2);
        emitTypeDefinition(emitter, tid);
        var g3: []const u8 = "#endif /* "; bufferedWriterWrite(&emitter.writer, g3);
        ctypeGuardWrite(&emitter.writer, ty.kind);
        bufferedWriterWrite(&emitter.writer, cname);
        var g4: []const u8 = " */\n"; bufferedWriterWrite(&emitter.writer, g4);
    }
    var tn: []const u8 = "\n";
    bufferedWriterWrite(&emitter.writer, tn);
    var fwd0: []const u8 = "/* Forward declarations */\n";
    bufferedWriterWrite(&emitter.writer, fwd0);
    var fi: usize = @intCast(usize, 0);
    while (fi < emitter.fn_slots_len) : (fi += @intCast(usize, 1)) {
        var f = faultIn(emitter, fi);
        if (f.module_id != module_id) continue;
        if ((f.is_extern & @intCast(u8, 1)) == @intCast(u8, 0) or f.is_variadic != @intCast(u8, 0)) {
            emitFunctionForwardDecl(emitter, f);
        }
    }
    var gd0: []const u8 = "/* Storage globals (extern decls) */\n";
    bufferedWriterWrite(&emitter.writer, gd0);
    emitGlobalExternDecls(emitter, module_id, @intCast(u8, 0), @intCast(u8, 1));
    var fnl: []const u8 = "\n";
    bufferedWriterWrite(&emitter.writer, fnl);
    var e0: []const u8 = "#endif /* ZIG_MODULE_";
    bufferedWriterWrite(&emitter.writer, e0);
    bufferedWriterWrite(&emitter.writer, gname[0..gn]);
    var e1: []const u8 = "_H */\n";
    bufferedWriterWrite(&emitter.writer, e1);
}

// D3-6: the per-function emission loop shared by `emitModule` (single-file
// mode; `all`=1, every slot) and `emitModuleFile` (multi-file mode; one
// module). The `R:` marker is compile-time-gated off (pal.markerWriteInt).
fn emitFunctionSet(emitter: *C89Emitter, module_id: u32, all: u8) void {
    var i: usize = @intCast(usize, 0);
    while (i < emitter.fn_slots_len) : (i += @intCast(usize, 1)) {
        alloc_mod.sandReset(emitter.alloc);
        var func = faultIn(emitter, i);
        // P6-pre: the current fn's spelling-plan key (its LIR spill slot offset —
        // unique per fn, stable across the `lir_slots` regrouping).
        emitter.plan_fn_key = emitter.fn_slots[emitter.fn_slots_start + i].disk_offset;
        if (all == @intCast(u8, 0)) {
            if (func.module_id != module_id) continue;
            if ((func.is_extern & @intCast(u8, 1)) != @intCast(u8, 0)) continue;
        }
        emitter.switch_cases = &func.switch_cases;
        if ((func.is_extern & @intCast(u8, 1)) == @intCast(u8, 0)) {
            debugLoadFnSpans(emitter, emitter.fn_slots[emitter.fn_slots_start + i], func.module_id, &func);
            lir_opt_mod.lirOptRun(emitter.alloc, emitter.registry, &func);
            emitFunctionSignature(emitter, &func);
            emitHoistedDecls(emitter, &func);
            var ft = emitter.registry.types_items[@intCast(usize, func.return_type)];
            if (ft.kind == type_mod.TypeKind.slice_type) {
                var rm: []const u8 = "R:"; pal.markerWriteInt(rm, func.name_id);
            }
            emitFunctionBody(emitter, &func);
        }
        if (func.is_pub == @intCast(u8, 1)) {
            var wr_name = interner_mod.stringInternerGet(emitter.interner, func.name_id);
            if (isMainName(wr_name) != @intCast(u8, 0)) {
                if (all != @intCast(u8, 0)) {
                    emitMainWrapper(emitter, func);
                } else if (module_id == @intCast(u32, 0)) {
                    emitMainWrapper(emitter, func);
                }
            }
        }
    }
}

// P4 fix round 2: the classification state (`classif` — pointer_only_map /
// needs_def_map / shared_set / needed_tuple_set) is loaded at `c89EmitterInit`
// from the `CompilerContext` and completed at the pre-emit boundary; the
// emitter reads only (the former `ptr_only_ids` fill loop is long gone).
pub fn emitModule(emitter: *C89Emitter, name: []const u8, c_includes: []u32) void {
    // Fix round 2: single-file mode still scans the full fn-slot range, so
    // precompute the whole-unit extern-definition set here.
    ensureExternDefinitionSet(emitter);
    // P12: the typedef order is planned ONCE at the pre-emit
    // `phase_EmissionClassification` boundary (`c89_plan`); this consumer
    // region reads the carried order and never sorts.
    var sorted: [*]u32 = emitter.plan.typedef_order;
    emitErrorCodePrologue(emitter);
    emitSpecialTypes(emitter, emitter.registry, sorted);
    emitModuleHeader(emitter, name, c_includes);
    emitGlobalDecls(emitter, @intCast(u32, 0), @intCast(u8, 1));
    alloc_mod.sandReset(emitter.alloc);
    emitGeneratedPrinters(emitter);
    emitFunctionSet(emitter, @intCast(u32, 0), @intCast(u8, 1));
    emitModuleFooter(emitter);
}

fn emitMainWrapper(emitter: *C89Emitter, func: LirFunction) void {
    var wur_name = interner_mod.stringInternerGet(emitter.interner, func.name_id);
    if (isMainName(wur_name) != @intCast(u8, 0)) {
        var wfn_mid = nm_mod.nameManglerMangle(emitter.mangler, func.name_id, @intCast(u8, 0), func.module_id);
        var wfn_name = interner_mod.stringInternerGet(emitter.interner, wfn_mid);
        var wrty = emitter.registry.types_items[@intCast(usize, func.return_type)];
        var wsig0: []const u8 = "int main(void) {\n";
        var wsig1: []const u8 = "int main(int argc, char** argv) {\n";
        var wcall0: []const u8 = "();\n";
        var wsig: []const u8 = wsig0;
        var wcall: []const u8 = wcall0;
        var w_argv_cast: []const u8 = "argv";
        if (func.params.len > @intCast(usize, 0)) {
            wsig = wsig1;
            if (func.params.len > @intCast(usize, 1) and func.params.items[@intCast(usize, 1)].type_id != @intCast(u32, 0)) {
                var wac = getCTypeName(emitter.registry, emitter.mangler, func.params.items[@intCast(usize, 1)].type_id);
                var wc_buf: [128]u8 = undefined;
                var wci: usize = @intCast(usize, 0);
                wc_buf[0] = @intCast(u8, '(');
                wci += @intCast(usize, 1);
                var wcj: usize = @intCast(usize, 0);
                while (wcj < wac.len and wci + @intCast(usize, 1) < @intCast(usize, 126)) : (wcj += @intCast(usize, 1)) { wc_buf[wci] = wac[wcj]; wci += @intCast(usize, 1); }
                wc_buf[wci] = @intCast(u8, ')'); wci += @intCast(usize, 1);
                wc_buf[wci] = @intCast(u8, 'a'); wci += @intCast(usize, 1);
                wc_buf[wci] = @intCast(u8, 'r'); wci += @intCast(usize, 1);
                wc_buf[wci] = @intCast(u8, 'g'); wci += @intCast(usize, 1);
                wc_buf[wci] = @intCast(u8, 'v'); wci += @intCast(usize, 1);
                var wc_mid = interner_mod.stringInternerIntern(emitter.interner, wc_buf[0..wci]);
                w_argv_cast = interner_mod.stringInternerGet(emitter.interner, wc_mid);
            }
            var wc1_buf: [256]u8 = undefined;
            var wc1i: usize = @intCast(usize, 0);
            var wc1pre: [7]u8 = [7]u8{ '(', 'a', 'r', 'g', 'c', ',', ' ' };
            while (wc1i < @intCast(usize, 7)) : (wc1i += @intCast(usize, 1)) { wc1_buf[wc1i] = wc1pre[wc1i]; }
            var wc1j: usize = @intCast(usize, 0);
            while (wc1j < w_argv_cast.len and wc1i + @intCast(usize, 1) < @intCast(usize, 250)) : (wc1j += @intCast(usize, 1)) { wc1_buf[wc1i] = w_argv_cast[wc1j]; wc1i += @intCast(usize, 1); }
            wc1_buf[wc1i] = @intCast(u8, ')'); wc1i += @intCast(usize, 1);
            wc1_buf[wc1i] = @intCast(u8, ';'); wc1i += @intCast(usize, 1);
            wc1_buf[wc1i] = @intCast(u8, '\n'); wc1i += @intCast(usize, 1);
            var wc1_mid = interner_mod.stringInternerIntern(emitter.interner, wc1_buf[0..wc1i]);
            var wcall1: []const u8 = interner_mod.stringInternerGet(emitter.interner, wc1_mid);
            wcall = wcall1;
        }
        bufferedWriterWrite(&emitter.writer, wsig);
        // Strict C89: block declarations must precede statements. The
        // error-union wrapper's result local therefore has to be declared
        // before the module-init calls; the assignment and return stay after
        // them. The void/int branches declare no local (unchanged).
        if (wrty.kind == type_mod.TypeKind.error_union_type) {
            var weu_c = getCTypeName(emitter.registry, emitter.mangler, func.return_type);
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
            bufferedWriterWrite(&emitter.writer, weu_c);
            var we1: []const u8 = " zT_main_result;\n"; bufferedWriterWrite(&emitter.writer, we1);
        }
        emitModuleInitCalls(emitter);
        if (wrty.kind == type_mod.TypeKind.void_type) {
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
            bufferedWriterWrite(&emitter.writer, wfn_name);
            bufferedWriterWrite(&emitter.writer, wcall);
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
            var wv2: []const u8 = "return 0;\n"; bufferedWriterWrite(&emitter.writer, wv2);
        } else if (wrty.kind == type_mod.TypeKind.error_union_type) {
            var wep = emitter.registry.eu_items[@intCast(usize, wrty.payload_idx)];
            var wpay = emitter.registry.types_items[@intCast(usize, wep.payload)];
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
            var we2: []const u8 = "zT_main_result = "; bufferedWriterWrite(&emitter.writer, we2);
            bufferedWriterWrite(&emitter.writer, wfn_name);
            bufferedWriterWrite(&emitter.writer, wcall);
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
            if (wpay.kind == type_mod.TypeKind.void_type) {
                var we4: []const u8 = "return zT_main_result.is_error ? zT_main_result.err : 0;\n"; bufferedWriterWrite(&emitter.writer, we4);
            } else {
                var we5: []const u8 = "return zT_main_result.is_error ? zT_main_result.data.err : (int)zT_main_result.data.payload;\n"; bufferedWriterWrite(&emitter.writer, we5);
            }
        } else {
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
            var wi1: []const u8 = "return (int)"; bufferedWriterWrite(&emitter.writer, wi1);
            bufferedWriterWrite(&emitter.writer, wfn_name);
            bufferedWriterWrite(&emitter.writer, wcall);
        }
        var ws4: []const u8 = "}\n\n"; bufferedWriterWrite(&emitter.writer, ws4);
        var wm: []const u8 = "WRAP:main\n"; pal.markerWrite(wm);
    }
}

fn emitGlobalDecls(emitter: *C89Emitter, module_id: u32, all: u8) void {
    emitGlobalExternDecls(emitter, module_id, all, @intCast(u8, 0));
}

fn moduleHasRuntimeInit(emitter: *C89Emitter, module_id: u32) bool {
    var gi: u32 = @intCast(u32, 0);
    while (gi < emitter.global_decls_len) : (gi += @intCast(u32, 1)) {
        var g = emitter.global_decls[@intCast(usize, gi)];
        if (g.module_id == module_id and g.has_runtime_init != @intCast(u8, 0)) return true;
    }
    return false;
}

fn emitModuleInitCalls(emitter: *C89Emitter) void {
    // Task 9 fix round 3 (Q7): the order is the dependency-ordered module list
    // computed by `phase_LIRLowering` (stable: registry order unless a global
    // initializer of one module reads another module's global).
    var oi: usize = @intCast(usize, 0);
    while (oi < emitter.module_init_order_len) : (oi += @intCast(usize, 1)) {
        var mid = emitter.module_init_order[oi];
        if (emitter.prune_active != @intCast(u8, 0)) {
            if (hash_mod.u32ToU32MapGet(&emitter.reachable, mid) == null) continue;
        }
        if (moduleHasRuntimeInit(emitter, mid)) {
            var mi_s: []const u8 = "__module_init";
            var mi_id = interner_mod.stringInternerIntern(emitter.interner, mi_s);
            var mi_mid = nm_mod.nameManglerMangle(emitter.mangler, mi_id, @intCast(u8, 0), mid);
            var mi_name = interner_mod.stringInternerGet(emitter.interner, mi_mid);
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
            bufferedWriterWrite(&emitter.writer, mi_name);
            var mi_cc: []const u8 = "();\n";
            bufferedWriterWrite(&emitter.writer, mi_cc);
        }
    }
}

pub fn emitModuleFile(emitter: *C89Emitter, module_id: u32, mod_name: []const u8) void {
    var h0: []const u8 = "#include \"";
    bufferedWriterWrite(&emitter.writer, h0);
    bufferedWriterWrite(&emitter.writer, mod_name);
    var h1: []const u8 = ".h\"\n";
    bufferedWriterWrite(&emitter.writer, h1);
    emitStdargInclude(emitter);
    emitBuiltinIncludes(emitter);
    emitModuleExternDecls(emitter, module_id);
    emitGlobalDecls(emitter, module_id, @intCast(u8, 0));
    alloc_mod.sandReset(emitter.alloc);
    emitGeneratedPrinters(emitter);
    emitFunctionSet(emitter, module_id, @intCast(u8, 0));
    emitModuleFooter(emitter);
}

pub fn emitHoistedDecls(emitter: *C89Emitter, lir_fn: *LirFunction) void {
    emitter.current_fn = lir_fn;
    emitter.current_fn_scope = nm_mod.nameManglerFnScope(emitter.mangler, lir_fn.name_id, lir_fn.module_id);
    emitter.dedup_count = @intCast(u32, 0);
    var max_temp: u32 = @intCast(u32, 256);
    var hti: usize = @intCast(usize, 0);
    while (hti < lir_fn.hoisted_temps.len) : (hti += @intCast(usize, 1)) {
        var htd = lir_fn.hoisted_temps.items[hti];
        if (htd.temp_id >= max_temp) { max_temp = htd.temp_id + @intCast(u32, 1); }
    }
    var raw_t2p = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 4) * max_temp, @intCast(usize, 4)) catch unreachable;
    var raw_tp = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 4) * max_temp, @intCast(usize, 4)) catch unreachable;
    var raw_tc = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 4) * max_temp, @intCast(usize, 4)) catch unreachable;
    var raw_wt = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 4) * max_temp, @intCast(usize, 4)) catch unreachable;
    var raw_fc = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 4) * max_temp, @intCast(usize, 4)) catch unreachable;
    var raw_wf = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 1) * max_temp, @intCast(usize, 1)) catch unreachable;
    var raw_rc = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 4) * max_temp, @intCast(usize, 4)) catch unreachable;
    var raw_dd = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 1) * max_temp, @intCast(usize, 1)) catch unreachable;
    var raw_lp = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 1) * max_temp, @intCast(usize, 1)) catch unreachable;
    var raw_pp = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 1) * max_temp, @intCast(usize, 1)) catch unreachable;
    var raw_nd = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 1) * max_temp, @intCast(usize, 1)) catch unreachable;
    var raw_wa = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 1) * max_temp, @intCast(usize, 1)) catch unreachable;
    var raw_pz = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 1) * max_temp, @intCast(usize, 1)) catch unreachable;
    var tid_to_pos = @ptrCast([*]u32, raw_t2p);
    var t2pos = @ptrCast([*]u32, raw_tp);
    var t2pos_conc = @ptrCast([*]u32, raw_tc);
    var written_type = @ptrCast([*]u32, raw_wt);
    var fact_carrier = @ptrCast([*]u32, raw_fc);
    var written_flag = @ptrCast([*]u8, raw_wf);
    var read_count = @ptrCast([*]u32, raw_rc);
    var dead_arr = @ptrCast([*]u8, raw_dd);
    var local_arr = @ptrCast([*]u8, raw_lp);
    var protected_arr = @ptrCast([*]u8, raw_pp);
    var no_decl_arr = @ptrCast([*]u8, raw_nd);
    var written_arr = @ptrCast([*]u8, raw_wa);
    var poison_arr = @ptrCast([*]u8, raw_pz);
    var tp: u32 = 0;
    while (tp < max_temp) : (tp += @intCast(u32, 1)) {
        tid_to_pos[@intCast(usize, tp)] = @intCast(u32, 0xFFFFFFFF);
        t2pos[@intCast(usize, tp)] = @intCast(u32, 0xFFFFFFFF);
        t2pos_conc[@intCast(usize, tp)] = @intCast(u32, 0xFFFFFFFF);
        written_type[@intCast(usize, tp)] = @intCast(u32, 0xFFFFFFFF);
        fact_carrier[@intCast(usize, tp)] = @intCast(u32, 0xFFFFFFFF);
        written_flag[@intCast(usize, tp)] = @intCast(u8, 0);
        read_count[@intCast(usize, tp)] = @intCast(u32, 0);
        dead_arr[@intCast(usize, tp)] = @intCast(u8, 0);
        local_arr[@intCast(usize, tp)] = @intCast(u8, 0);
        protected_arr[@intCast(usize, tp)] = @intCast(u8, 0);
        no_decl_arr[@intCast(usize, tp)] = @intCast(u8, 0);
        written_arr[@intCast(usize, tp)] = @intCast(u8, 0);
        poison_arr[@intCast(usize, tp)] = @intCast(u8, 0);
    }
    // P3-M1 (review F2): map every hoisted declaration to the span of the inst
    // that owns/defines its temp (spec §7.3 "row = owning statement"). Off by
    // default: no table, no scan, no allocation.
    var temp_span: [*]u32 = undefined;
    if (emitter.debug_map != null) {
        var raw_ts = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 4) * max_temp, @intCast(usize, 4)) catch unreachable;
        temp_span = @ptrCast([*]u32, raw_ts);
        var ts_i: u32 = 0;
        while (ts_i < max_temp) : (ts_i += @intCast(u32, 1)) { temp_span[@intCast(usize, ts_i)] = @intCast(u32, 0xFFFFFFFF); }
        var src_len = @intCast(usize, emitter.dbg_src_len);
        if (emitter.dbg_spans_len > @intCast(usize, 0)) {
            var ds_bi: usize = @intCast(usize, 0);
            while (ds_bi < lir_fn.blocks.len) : (ds_bi += @intCast(usize, 1)) {
                var ds_bb = &lir_fn.blocks.items[ds_bi];
                var ds_ii: usize = @intCast(usize, 0);
                while (ds_ii < ds_bb.insts.len) : (ds_ii += @intCast(usize, 1)) {
                    var ds_t = debugInstDefTemp(ds_bb.insts.items[ds_ii], lir_fn);
                    if (ds_t < max_temp and temp_span[@intCast(usize, ds_t)] == @intCast(u32, 0xFFFFFFFF)) {
                        var ds_sp = debug_map.debugSpanLookup(emitter.dbg_spans[0..emitter.dbg_spans_len], @intCast(u32, ds_bi), @intCast(u32, ds_ii));
                        if (ds_sp != @intCast(u32, 0) and @intCast(usize, ds_sp) < src_len) temp_span[@intCast(usize, ds_t)] = ds_sp;
                    }
                }
            }
        }
        // Synthetic/EOF-only defs: attribute to the function declaration line
        // rather than emitting an out-of-file line number.
        if (emitter.dbg_fn_span != @intCast(u32, 0)) {
            var fb_i: usize = @intCast(usize, 0);
            while (fb_i < lir_fn.hoisted_temps.len) : (fb_i += @intCast(usize, 1)) {
                var fb_t = lir_fn.hoisted_temps.items[fb_i].temp_id;
                if (fb_t < max_temp and temp_span[@intCast(usize, fb_t)] == @intCast(u32, 0xFFFFFFFF)) {
                    temp_span[@intCast(usize, fb_t)] = emitter.dbg_fn_span;
                }
            }
        }
    }
    hti = @intCast(usize, 0);
    while (hti < lir_fn.hoisted_temps.len) : (hti += @intCast(usize, 1)) {
        var htd = lir_fn.hoisted_temps.items[hti];
        var htt_m: []const u8 = "HTT:t"; pal.markerWrite(htt_m);
        var htt_tb: [10]u8 = undefined; var htt_tl = itoa_mod.itoa(htd.temp_id, htt_tb[0..]); var htt_ts: usize = @intCast(usize, 9) - @intCast(usize, htt_tl); pal.markerWrite(htt_tb[htt_ts..@intCast(usize, 9)]);
        var htt_ym: []const u8 = "Y"; pal.markerWriteInt(htt_ym, htd.type_id);
        if (htd.temp_id < max_temp) {
            tid_to_pos[@intCast(usize, htd.temp_id)] = @intCast(u32, hti);
            if (t2pos[@intCast(usize, htd.temp_id)] == @intCast(u32, 0xFFFFFFFF)) {
                t2pos[@intCast(usize, htd.temp_id)] = @intCast(u32, hti);
            }
            if (htd.type_id != type_mod.TYPE_UNDEFINED and t2pos_conc[@intCast(usize, htd.temp_id)] == @intCast(u32, 0xFFFFFFFF)) {
                t2pos_conc[@intCast(usize, htd.temp_id)] = @intCast(u32, hti);
            }
        }
    }
    emitter.d4_wtype = written_type;
    emitter.d4_wflag = written_flag;
    emitter.d4_fcar = fact_carrier;
    emitter.d4_t2p = tid_to_pos;
    emitter.t2pos = t2pos;
    emitter.t2pos_conc = t2pos_conc;
    emitter.t2pos_max = max_temp;
    var local_name_ids = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 128) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
    var local_types = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, 128) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
    var local_cap: u32 = @intCast(u32, 128);
    var local_count: u32 = @intCast(u32, 0);
    var pi: usize = @intCast(usize, 0);
    while (pi < lir_fn.params.len) : (pi += @intCast(usize, 1)) {
        if (local_count >= local_cap) {
            var n_cap: u32 = local_cap * @intCast(u32, 2);
            var n_ni = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, n_cap) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
            var n_nt = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, n_cap) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
            var n_ft = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.persist_alloc, @intCast(usize, n_cap) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
            var n_fn = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.persist_alloc, @intCast(usize, n_cap) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
            var gi: u32 = @intCast(u32, 0);
            while (gi < local_count) : (gi += @intCast(u32, 1)) {
                n_ni[@intCast(usize, gi)] = local_name_ids[@intCast(usize, gi)];
                n_nt[@intCast(usize, gi)] = local_types[@intCast(usize, gi)];
                n_ft[@intCast(usize, gi)] = emitter.fl_temps[@intCast(usize, gi)];
                n_fn[@intCast(usize, gi)] = emitter.fl_name_ids[@intCast(usize, gi)];
            }
            local_name_ids = n_ni;
            local_types = n_nt;
            emitter.fl_temps = n_ft;
            emitter.fl_name_ids = n_fn;
            local_cap = n_cap;
        }
        var p = lir_fn.params.items[pi];
        local_name_ids[@intCast(usize, local_count)] = p.name_id;
        local_types[@intCast(usize, local_count)] = p.type_id;
        emitter.fl_temps[@intCast(usize, local_count)] = p.temp_id;
        emitter.fl_name_ids[@intCast(usize, local_count)] = p.name_id;
        local_count += @intCast(u32, 1);
    }
    emitter.fl_count = local_count;
    var p0m: []const u8 = "P0:lc="; pal.measureMarkerWriteInt(p0m, local_count);
    var dbi: usize = @intCast(usize, 0);
    while (dbi < lir_fn.blocks.len) : (dbi += @intCast(usize, 1)) {
        var dbb = &lir_fn.blocks.items[dbi];
        var dii: usize = @intCast(usize, 0);
        while (dii < dbb.insts.len) : (dii += @intCast(usize, 1)) {
            var dinst = dbb.insts.items[dii];
            switch (dinst) {
                .decl_local => |dl| {
                    if (local_count >= local_cap) {
                        var n_cap: u32 = local_cap * @intCast(u32, 2);
                        var n_ni = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, n_cap) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
                        var n_nt = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, n_cap) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
                        var n_ft = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.persist_alloc, @intCast(usize, n_cap) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
                        var n_fn = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.persist_alloc, @intCast(usize, n_cap) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
                        var gi: u32 = @intCast(u32, 0);
                        while (gi < local_count) : (gi += @intCast(u32, 1)) {
                            n_ni[@intCast(usize, gi)] = local_name_ids[@intCast(usize, gi)];
                            n_nt[@intCast(usize, gi)] = local_types[@intCast(usize, gi)];
                            n_ft[@intCast(usize, gi)] = emitter.fl_temps[@intCast(usize, gi)];
                            n_fn[@intCast(usize, gi)] = emitter.fl_name_ids[@intCast(usize, gi)];
                        }
                        local_name_ids = n_ni;
                        local_types = n_nt;
                        emitter.fl_temps = n_ft;
                        emitter.fl_name_ids = n_fn;
                        local_cap = n_cap;
                    }
                     var p1m: []const u8 = "P1:t"; pal.markerWrite(p1m);
                     var p1tb: [20]u8 = undefined; var p1tl = itoa_mod.itoa(dl.temp, p1tb[0..]); var p1ts: usize = @intCast(usize, 19) - @intCast(usize, p1tl); pal.markerWrite(p1tb[p1ts..@intCast(usize, 19)]);
                     var p1tn: []const u8 = "T"; pal.markerWrite(p1tn);
                     var p1db: [20]u8 = undefined; var p1dl = itoa_mod.itoa(dl.type_id, p1db[0..]); var p1ds: usize = @intCast(usize, 19) - @intCast(usize, p1dl); pal.markerWrite(p1db[p1ds..@intCast(usize, 19)]);
                     var p1nn: []const u8 = "N"; pal.markerWriteInt(p1nn, dl.name_id);
                    local_name_ids[@intCast(usize, local_count)] = dl.name_id;
                    local_types[@intCast(usize, local_count)] = dl.type_id;
                    emitter.fl_temps[@intCast(usize, local_count)] = dl.temp;
                    emitter.fl_name_ids[@intCast(usize, local_count)] = dl.name_id;
                    emitter.fl_count = local_count + @intCast(u32, 1);
                    local_count += @intCast(u32, 1);
                },

                .tail_call => {},
                .va_start => {},
                .va_arg => {},
                .va_end => {},
                .load_bitfield => {},
                .store_bitfield => {},
                else => {},
            }
        }
    }
    var d2c: []const u8 = "P2:lc="; pal.markerWriteInt(d2c, local_count);
    var bb_idx: usize = @intCast(usize, 0);
    while (bb_idx < lir_fn.blocks.len) : (bb_idx += @intCast(usize, 1)) {
        var bb = &lir_fn.blocks.items[bb_idx];
        var ii: usize = @intCast(usize, 0);
        while (ii < bb.insts.len) : (ii += @intCast(usize, 1)) {
            var inst = bb.insts.items[ii];
            switch (inst) {
                .assign => |a| {
                    if (a.src < max_temp) {
                        var src_p = tid_to_pos[@intCast(usize, a.src)];
                        if (src_p != @intCast(u32, 0xFFFFFFFF) and a.dst < max_temp) {
                            var dst_p = tid_to_pos[@intCast(usize, a.dst)];
                            if (dst_p != @intCast(u32, 0xFFFFFFFF)) {
                                var src_ty = writtenTempType(written_type, written_flag, lir_fn, src_p);
                                written_type[@intCast(usize, dst_p)] = src_ty;
                                var p3m: []const u8 = "P3:d"; pal.markerWrite(p3m);
                                var p3db: [10]u8 = undefined; var p3dl = itoa_mod.itoa(a.dst, p3db[0..]); var p3ds: usize = @intCast(usize, 9) - @intCast(usize, p3dl); pal.markerWrite(p3db[p3ds..@intCast(usize, 9)]);
                                var p3sm: []const u8 = "s"; pal.markerWrite(p3sm);
                                var p3sb: [10]u8 = undefined; var p3sl = itoa_mod.itoa(a.src, p3sb[0..]); var p3ss: usize = @intCast(usize, 9) - @intCast(usize, p3sl); pal.markerWrite(p3sb[p3ss..@intCast(usize, 9)]);
                                var p3tm: []const u8 = "t"; pal.markerWrite(p3tm);
                                var p3tb: [10]u8 = undefined; var p3tl = itoa_mod.itoa(src_ty, p3tb[0..]); var p3ts: usize = @intCast(usize, 9) - @intCast(usize, p3tl); pal.markerWrite(p3tb[p3ts..@intCast(usize, 9)]);
                                var p3hm: []const u8 = "h"; pal.markerWrite(p3hm);
                                var p3hb: [10]u8 = undefined; var p3hl = itoa_mod.itoa(lir_fn.hoisted_temps.items[@intCast(usize, dst_p)].type_id, p3hb[0..]); var p3hs: usize = @intCast(usize, 9) - @intCast(usize, p3hl); pal.markerWrite(p3hb[p3hs..@intCast(usize, 9)]);
                                var p3im: []const u8 = "i"; pal.markerWriteInt(p3im, @intCast(u32, (bb_idx << @intCast(usize, 16)) | ii));
                                written_flag[@intCast(usize, dst_p)] = @intCast(u8, 1);
                            }
                        }
                    }
                },
                .float_const => |fc| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, fc.result, type_mod.TYPE_F64, @intCast(u8, 1));
                },
                .int_const => |ic| {
                    if (ic.result < max_temp) {
                        var dp = tid_to_pos[@intCast(usize, ic.result)];
                        if (dp != @intCast(u32, 0xFFFFFFFF)) {
                            written_type[@intCast(usize, dp)] = planConstCarrierAt(emitter, bb_idx, ii, lir_fn.hoisted_temps.items[@intCast(usize, dp)].type_id);
                            written_flag[@intCast(usize, dp)] = @intCast(u8, 1);
                            if (ic.width_bits != @intCast(u8, 0) and lir_fn.hoisted_temps.items[@intCast(usize, dp)].type_id == type_mod.TYPE_INT_LIT) {
                                fact_carrier[@intCast(usize, dp)] = written_type[@intCast(usize, dp)];
                            }
                        }
                    }
                },
                .enum_const => |ec| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, ec.result, ec.type_id, @intCast(u8, 1));
                },
                .string_const => |sc| {
                    writeTempTypeOwn(written_type, written_flag, tid_to_pos, max_temp, sc.result, lir_fn, @intCast(u8, 1));
                },
                .bool_const => |bc| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, bc.result, type_mod.TYPE_BOOL, @intCast(u8, 1));
                },
                .binary => |b| {
                    if (b.result < max_temp) {
                        var dp = tid_to_pos[@intCast(usize, b.result)];
                        if (dp != @intCast(u32, 0xFFFFFFFF)) {
                            var lhs_p = tid_to_pos[@intCast(usize, b.lhs)];
                            if (lhs_p != @intCast(u32, 0xFFFFFFFF)) {
                                var lhs_ty = writtenTempType(written_type, written_flag, lir_fn, lhs_p);
                                var lt = emitter.registry.types_items[@intCast(usize, lhs_ty)];
                                if (lt.kind == TypeKind.array_type) {
                                    var ap = emitter.registry.array_items[@intCast(usize, lt.payload_idx)];
                                    lhs_ty = type_mod.typeRegistryGetOrCreatePtr(emitter.registry, ap.elem, false);
                                }
                                written_type[@intCast(usize, dp)] = lhs_ty;
                                written_flag[@intCast(usize, dp)] = @intCast(u8, 1);
                            }
                        }
                    }
                },
                .call_direct => |cd_slot| {
                    var cd = lir_mod.lirSideGetCallDirect(lir_fn, cd_slot);
                    if (cd.result < max_temp) {
                        var dp = tid_to_pos[@intCast(usize, cd.result)];
                        if (dp != @intCast(u32, 0xFFFFFFFF)) {
                            if (cd.return_type != type_mod.TYPE_UNDEFINED) {
                                written_type[@intCast(usize, dp)] = cd.return_type;
                            } else {
                                written_type[@intCast(usize, dp)] = type_mod.TYPE_UNDEFINED;
                            }
                            var p3m: []const u8 = "P3:r"; pal.markerWrite(p3m);
                            var p3rb: [20]u8 = undefined; var p3rl = itoa_mod.itoa(cd.result, p3rb[0..]); var p3rs: usize = @intCast(usize, 19) - @intCast(usize, p3rl); pal.markerWrite(p3rb[p3rs..@intCast(usize, 19)]);
                            var p3tn: []const u8 = "T"; pal.markerWrite(p3tn);
                            var p3tb: [20]u8 = undefined; var p3tl = itoa_mod.itoa(cd.return_type, p3tb[0..]); var p3ts: usize = @intCast(usize, 19) - @intCast(usize, p3tl); pal.markerWrite(p3tb[p3ts..@intCast(usize, 19)]);
                            var p3wn: []const u8 = "W"; pal.markerWriteInt(p3wn, written_type[@intCast(usize, dp)]);
                            written_flag[@intCast(usize, dp)] = @intCast(u8, 2);
                        }
                    }
                },
                .tail_call => |tc_slot| {
                    var tc = lir_mod.lirSideGetTailCall(lir_fn, tc_slot);
                    if (tc.result < max_temp) {
                        var dp = tid_to_pos[@intCast(usize, tc.result)];
                        if (dp != @intCast(u32, 0xFFFFFFFF)) {
                            if (tc.return_type != type_mod.TYPE_UNDEFINED) {
                                written_type[@intCast(usize, dp)] = tc.return_type;
                            } else {
                                written_type[@intCast(usize, dp)] = type_mod.TYPE_UNDEFINED;
                            }
                            var p3m: []const u8 = "P3:r"; pal.markerWrite(p3m);
                            var p3rb: [20]u8 = undefined; var p3rl = itoa_mod.itoa(tc.result, p3rb[0..]); var p3rs: usize = @intCast(usize, 19) - @intCast(usize, p3rl); pal.markerWrite(p3rb[p3rs..@intCast(usize, 19)]);
                            var p3tn: []const u8 = "T"; pal.markerWrite(p3tn);
                            var p3tb: [20]u8 = undefined; var p3tl = itoa_mod.itoa(tc.return_type, p3tb[0..]); var p3ts: usize = @intCast(usize, 19) - @intCast(usize, p3tl); pal.markerWrite(p3tb[p3ts..@intCast(usize, 19)]);
                            var p3wn: []const u8 = "W"; pal.markerWriteInt(p3wn, written_type[@intCast(usize, dp)]);
                            written_flag[@intCast(usize, dp)] = @intCast(u8, 2);
                        }
                    }
                },
                .call => |cl| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, cl.result, type_mod.TYPE_UNDEFINED, @intCast(u8, 2));
                },
                .int_cast => |ic| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, ic.result, ic.target, @intCast(u8, 1));
                },
                .int_cast_checked => |ic| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, ic.result, ic.target, @intCast(u8, 1));
                },
                .width_wrap => |ww| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, ww.result, ww.result_type, @intCast(u8, 1));
                },
                .int_to_float => |itf| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, itf.result, itf.target, @intCast(u8, 1));
                },
                .float_cast => |fc| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, fc.result, fc.target, @intCast(u8, 1));
                },
                .load_index => |li| {
                    writeTempTypeOwn(written_type, written_flag, tid_to_pos, max_temp, li.result, lir_fn, @intCast(u8, 1));
                },
                .unary => |u| {
                    if (u.result < max_temp) {
                        var dp = tid_to_pos[@intCast(usize, u.result)];
                        if (dp != @intCast(u32, 0xFFFFFFFF)) {
                            var op_p = tid_to_pos[@intCast(usize, u.operand)];
                            if (op_p != @intCast(u32, 0xFFFFFFFF)) {
                                var op_ty = writtenTempType(written_type, written_flag, lir_fn, op_p);
                                written_type[@intCast(usize, dp)] = op_ty;
                                written_flag[@intCast(usize, dp)] = @intCast(u8, 1);
                            }
                        }
                    }
                },
                .load => |l| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, l.result, type_mod.TYPE_U8, @intCast(u8, 1));
                },
                .addr_of => |ao| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, ao.result, type_mod.TYPE_U32, @intCast(u8, 1));
                },
                .addr_of_field => |aof| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, aof.result, type_mod.TYPE_U32, @intCast(u8, 1));
                },
                .make_slice => |ms| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, ms.result, ms.type_id, @intCast(u8, 1));
                },
                .load_global => |lg2| {
                    if (lg2.result < max_temp) {
                        var lg2_dp = tid_to_pos[@intCast(usize, lg2.result)];
                        if (lg2_dp != @intCast(u32, 0xFFFFFFFF)) {
                            var lg2_ht = lir_fn.hoisted_temps.items[@intCast(usize, lg2_dp)];
                            if (isLargeModuleVarArrayType(emitter, lg2_ht.type_id)) {
                                written_flag[@intCast(usize, lg2_dp)] = @intCast(u8, 3);
                            }
                        }
                    }
                },
                .load_field => |lf| {
                    writeTempTypeOwn(written_type, written_flag, tid_to_pos, max_temp, lf.result, lir_fn, @intCast(u8, 1));
                },
                .load_bitfield => |lb| {
                    writeTempTypeOwn(written_type, written_flag, tid_to_pos, max_temp, lb.result, lir_fn, @intCast(u8, 1));
                },
                .store_bitfield => {},
                .ptr_cast => |pc| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, pc.result, pc.target, @intCast(u8, 1));
                },
                .int_to_ptr => |itp| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, itp.result, itp.target, @intCast(u8, 1));
                },
                .ptr_to_int => |pti| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, pti.result, type_mod.TYPE_USIZE, @intCast(u8, 1));
                },
                .load_local => |ll| {
                    if (ll.result < max_temp) {
                        var dp = tid_to_pos[@intCast(usize, ll.result)];
                        if (dp != @intCast(u32, 0xFFFFFFFF)) {
                            var li: u32 = @intCast(u32, 0);
                            var found_p: u8 = @intCast(u8, 0);
                            while (li < local_count) : (li += @intCast(u32, 1)) {
                                if (local_name_ids[@intCast(usize, li)] == ll.name_id) {
                                    written_type[@intCast(usize, dp)] = local_types[@intCast(usize, li)];
                                    written_flag[@intCast(usize, dp)] = @intCast(u8, 1);
                                    found_p = @intCast(u8, 1);
                                    break;
                                }
                            }
                            var lls: []const u8 = "LLd:"; pal.markerWrite(lls);
                            var lln = ll.result; dbgPrintU32(lln);
                            var lls2: []const u8 = "="; pal.markerWrite(lls2);
                            if (found_p != @intCast(u8, 0)) {
                                var llty = written_type[@intCast(usize, dp)];
                                dbgPrintU32(llty);
                            } else {
                                var llmiss: []const u8 = "MISS"; pal.markerWrite(llmiss);
                            }
                            var lls3: []const u8 = " "; pal.markerWrite(lls3);
                        }
                    }
                },
                .store_local => |sl| {
                    if (sl.value < max_temp) {
                        var li2: u32 = @intCast(u32, 0);
                        while (li2 < local_count) : (li2 += @intCast(u32, 1)) {
                            if (local_name_ids[@intCast(usize, li2)] == sl.name_id) {
                                var src_p = tid_to_pos[@intCast(usize, sl.value)];
                                if (src_p != @intCast(u32, 0xFFFFFFFF)) {
                                    var ss_ty = writtenTempType(written_type, written_flag, lir_fn, src_p);
                                    local_types[@intCast(usize, li2)] = ss_ty;
                                }
                                break;
                            }
                        }
                    }
                },
                .va_arg => |va| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, va.result, va.type_id, @intCast(u8, 1));
                },
                .va_start => |vs| {
                    writeTempType(written_type, written_flag, tid_to_pos, max_temp, vs.va_list_temp, type_mod.TYPE_VA_LIST, @intCast(u8, 1));
                },
                .va_end => {},
                .add_with_overflow => |o| { writeTempType(written_type, written_flag, tid_to_pos, max_temp, o.result, o.result_type, @intCast(u8, 1)); },
                .sub_with_overflow => |o| { writeTempType(written_type, written_flag, tid_to_pos, max_temp, o.result, o.result_type, @intCast(u8, 1)); },
                .mul_with_overflow => |o| { writeTempType(written_type, written_flag, tid_to_pos, max_temp, o.result, o.result_type, @intCast(u8, 1)); },
                .shl_with_overflow => |o| { writeTempType(written_type, written_flag, tid_to_pos, max_temp, o.result, o.result_type, @intCast(u8, 1)); },
                .neg_with_overflow => |o| { writeTempType(written_type, written_flag, tid_to_pos, max_temp, o.result, o.result_type, @intCast(u8, 1)); },
                .overflow_flag => |o| { writeTempType(written_type, written_flag, tid_to_pos, max_temp, o.result, type_mod.TYPE_U32, @intCast(u8, 1)); },
                else => {},
            }
        }
    }
    var lbi: u32 = @intCast(u32, 0);
    while (lbi < emitter.fl_count) : (lbi += @intCast(u32, 1)) {
        var lt = emitter.fl_temps[@intCast(usize, lbi)];
        if (lt < max_temp) {
            var lp = tid_to_pos[@intCast(usize, lt)];
            if (lp != @intCast(u32, 0xFFFFFFFF)) {
                local_arr[@intCast(usize, lp)] = @intCast(u8, 1);
            }
        }
    }
    dceMarkLoadGlobalAliases(lir_fn, max_temp, tid_to_pos, no_decl_arr);
    dceMarkAllReads(lir_fn, max_temp, tid_to_pos, read_count, protected_arr, no_decl_arr, emitter);
    var raw_lr = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, local_count) * @intCast(usize, 1), @intCast(usize, 1)) catch unreachable;
    var local_read_arr = @ptrCast([*]u8, raw_lr);
    var lrz: u32 = @intCast(u32, 0);
    while (lrz < local_count) : (lrz += @intCast(u32, 1)) { local_read_arr[@intCast(usize, lrz)] = @intCast(u8, 0); }
    var lrp: u32 = @intCast(u32, 0);
    while (lrp < local_count) : (lrp += @intCast(u32, 1)) {
        var lrt = emitter.fl_temps[@intCast(usize, lrp)];
        if (lrt < max_temp) {
            var lrpos = tid_to_pos[@intCast(usize, lrt)];
            if (lrpos != @intCast(u32, 0xFFFFFFFF) and lrpos < @intCast(u32, lir_fn.hoisted_temps.len)) {
                if (read_count[@intCast(usize, lrpos)] > @intCast(u32, 0)) { local_read_arr[@intCast(usize, lrp)] = @intCast(u8, 1); }
            }
        }
    }
    var lrb_idx: usize = @intCast(usize, 0);
    while (lrb_idx < lir_fn.blocks.len) : (lrb_idx += @intCast(usize, 1)) {
        var lrbb = &lir_fn.blocks.items[lrb_idx];
        var lrii: usize = @intCast(usize, 0);
        while (lrii < lrbb.insts.len) : (lrii += @intCast(usize, 1)) {
            var lrinst = lrbb.insts.items[lrii];
            var lr_nid: u32 = @intCast(u32, 0xFFFFFFFF);
            switch (lrinst) {
                .load_local => |ll| { lr_nid = ll.name_id; },
                .load_field => |lf| { if (lf.name_id != @intCast(u32, 0)) { lr_nid = lf.name_id; } },
                .load_bitfield => |lb| { if (lb.name_id != @intCast(u32, 0)) { lr_nid = lb.name_id; } },
                .load_index => |li| { if (li.name_id != @intCast(u32, 0)) { lr_nid = li.name_id; } },
                else => {},
            }
            if (lr_nid != @intCast(u32, 0xFFFFFFFF)) {
                var lrm: u32 = @intCast(u32, 0);
                while (lrm < local_count) : (lrm += @intCast(u32, 1)) {
                    if (emitter.fl_name_ids[@intCast(usize, lrm)] == lr_nid) { local_read_arr[@intCast(usize, lrm)] = @intCast(u8, 1); }
                }
            }
        }
    }
    var dbg_li: u32 = @intCast(u32, 0);
    while (dbg_li < local_count) : (dbg_li += @intCast(u32, 1)) {
        if (local_read_arr[@intCast(usize, dbg_li)] == @intCast(u8, 0) and dbg_li >= @intCast(u32, lir_fn.params.len)) {
            var dbg_nm = nm_mod.nameManglerMintLocal(emitter.mangler, emitter.fl_name_ids[@intCast(usize, dbg_li)], emitter.current_fn_scope);
            var dbg_m: []const u8 = "DBGDEAD:"; pal.markerWrite(dbg_m);
            pal.markerWrite(dbg_nm);
            var dbg_t: []const u8 = " t="; pal.markerWrite(dbg_t);
            var dbg_tb: [10]u8 = undefined;
            var dbg_tl = itoa_mod.itoa(emitter.fl_temps[@intCast(usize, dbg_li)], dbg_tb[0..]);
            var dbg_ti = @intCast(u32, 9) - dbg_tl;
            var dbg_ts: usize = @intCast(usize, dbg_ti);
            var dbg_te: usize = @intCast(usize, 9);
            pal.markerWrite(dbg_tb[dbg_ts..dbg_te]);
            var dbg_r: []const u8 = " rc="; pal.markerWrite(dbg_r);
            var dbg_rcb: [10]u8 = undefined;
            var dbg_lt = emitter.fl_temps[@intCast(usize, dbg_li)];
            if (dbg_lt < max_temp) {
                var dbg_lp = tid_to_pos[@intCast(usize, dbg_lt)];
                if (dbg_lp != @intCast(u32, 0xFFFFFFFF) and dbg_lp < @intCast(u32, lir_fn.hoisted_temps.len)) {
                    var dbg_rc = read_count[@intCast(usize, dbg_lp)];
                    var dbg_rcl = itoa_mod.itoa(dbg_rc, dbg_rcb[0..]);
                    var dbg_rci = @intCast(u32, 9) - dbg_rcl;
                    var dbg_rcs: usize = @intCast(usize, dbg_rci);
                    var dbg_rce: usize = @intCast(usize, 9);
                    pal.markerWrite(dbg_rcb[dbg_rcs..dbg_rce]);
                } else {
                    var dbg_m2: []const u8 = "NOTMP"; pal.markerWrite(dbg_m2);
                }
            } else {
                var dbg_m3: []const u8 = "OOR"; pal.markerWrite(dbg_m3);
            }
            var dbg_nl: []const u8 = "\n"; pal.markerWrite(dbg_nl);
        }
    }
    var raw_ld = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, lir_fn.hoisted_temps.len) * @intCast(usize, 1), @intCast(usize, 1)) catch unreachable;
    var ldead_arr = @ptrCast([*]u8, raw_ld);
    var ldz: usize = @intCast(usize, 0);
    while (ldz < lir_fn.hoisted_temps.len) : (ldz += @intCast(usize, 1)) { ldead_arr[ldz] = @intCast(u8, 0); }
    var ldp: u32 = @intCast(u32, 0);
    while (ldp < local_count) : (ldp += @intCast(u32, 1)) {
        if (local_read_arr[@intCast(usize, ldp)] == @intCast(u8, 0) and ldp >= @intCast(u32, lir_fn.params.len)) {
            var ldlt = emitter.fl_temps[@intCast(usize, ldp)];
            if (ldlt < max_temp) {
                var ldpos = tid_to_pos[@intCast(usize, ldlt)];
                if (ldpos != @intCast(u32, 0xFFFFFFFF) and ldpos < @intCast(u32, lir_fn.hoisted_temps.len)) {
                    ldead_arr[ldpos] = @intCast(u8, 1);
                }
            }
        }
    }
    var bb_inst_total: u32 = @intCast(u32, 0);
    var bbb_idx: usize = @intCast(usize, 0);
    while (bbb_idx < lir_fn.blocks.len) : (bbb_idx += @intCast(usize, 1)) {
        bb_inst_total += @intCast(u32, lir_fn.blocks.items[bbb_idx].insts.len);
    }
    var raw_rel = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, bb_inst_total) * @intCast(usize, 1), @intCast(usize, 1)) catch unreachable;
    var rel_arr = @ptrCast([*]u8, raw_rel);
    var rel_z: u32 = @intCast(u32, 0);
    while (rel_z < bb_inst_total) : (rel_z += @intCast(u32, 1)) { rel_arr[@intCast(usize, rel_z)] = @intCast(u8, 0); }
    var dce_changed: u8 = @intCast(u8, 1);
    while (dce_changed == @intCast(u8, 1)) {
        dce_changed = @intCast(u8, 0);
        var bb_idx2: usize = @intCast(usize, 0);
        var rel_base: u32 = @intCast(u32, 0);
        while (bb_idx2 < lir_fn.blocks.len) : (bb_idx2 += @intCast(usize, 1)) {
            var bb2 = &lir_fn.blocks.items[bb_idx2];
            var ii2: usize = @intCast(usize, 0);
            while (ii2 < bb2.insts.len) : (ii2 += @intCast(usize, 1)) {
                var rel_idx = rel_base + @intCast(u32, ii2);
                var inst2 = bb2.insts.items[ii2];
                if (rel_arr[@intCast(usize, rel_idx)] == @intCast(u8, 0)) {
                    var dce_rp = dceResultPos(max_temp, tid_to_pos, inst2);
                    if (dce_rp != @intCast(u32, 0xFFFFFFFF)) {
                        if (local_arr[@intCast(usize, dce_rp)] == @intCast(u8, 0) or ldead_arr[@intCast(usize, dce_rp)] != @intCast(u8, 0)) {
                            if (read_count[@intCast(usize, dce_rp)] == @intCast(u32, 0)) {
                                dead_arr[@intCast(usize, dce_rp)] = @intCast(u8, 1);
                                dceReleaseOperands(max_temp, tid_to_pos, read_count, inst2);
                                rel_arr[@intCast(usize, rel_idx)] = @intCast(u8, 1);
                                dce_changed = @intCast(u8, 1);
                            }
                        }
                    }
                }
            }
            rel_base += @intCast(u32, bb2.insts.len);
        }
    }
    var dd_idx: usize = @intCast(usize, 0);
    while (dd_idx < lir_fn.hoisted_temps.len) : (dd_idx += @intCast(usize, 1)) {
        var dd_td = lir_fn.hoisted_temps.items[dd_idx];
        if (dd_td.temp_id < @intCast(u32, lir_fn.params.len)) { dead_arr[dd_idx] = @intCast(u8, 0); continue; }
        if (local_arr[dd_idx] != @intCast(u8, 0)) {
            if (ldead_arr[dd_idx] != @intCast(u8, 0)) { dead_arr[dd_idx] = @intCast(u8, 1); } else { dead_arr[dd_idx] = @intCast(u8, 0); }
            continue;
        }
        if (protected_arr[dd_idx] != @intCast(u8, 0)) { dead_arr[dd_idx] = @intCast(u8, 0); continue; }
        if (read_count[dd_idx] == @intCast(u32, 0)) {
            dead_arr[dd_idx] = @intCast(u8, 1);
        } else {
            dead_arr[dd_idx] = @intCast(u8, 0);
        }
    }
    emitter.d4_dead = dead_arr;
    emitter.d4_max_temp = max_temp;
    emitter.d4_local = local_arr;
    emitter.d4_nodecl = no_decl_arr;
    emitter.d4_lread = local_read_arr;
    emitNestCompute(emitter, lir_fn);
    var dbg2_li: usize = @intCast(usize, 0);
    while (dbg2_li < lir_fn.hoisted_temps.len) : (dbg2_li += @intCast(usize, 1)) {
        var dbg2_td = lir_fn.hoisted_temps.items[dbg2_li];
        if (dbg2_td.temp_id == @intCast(u32, 4779)) {
            var dbg2_m: []const u8 = "DBG4779:dead="; pal.markerWrite(dbg2_m);
            var dbg2_b: [10]u8 = undefined;
            var dbg2_l = itoa_mod.itoa(dead_arr[dbg2_li], dbg2_b[0..]);
            var dbg2_i = @intCast(u32, 9) - dbg2_l;
            var dbg2_s: usize = @intCast(usize, dbg2_i);
            var dbg2_e: usize = @intCast(usize, 9);
            pal.markerWrite(dbg2_b[dbg2_s..dbg2_e]);
            var dbg2_r: []const u8 = " rc="; pal.markerWrite(dbg2_r);
            var dbg2_rb: [10]u8 = undefined;
            var dbg2_rl = itoa_mod.itoa(read_count[dbg2_li], dbg2_rb[0..]);
            var dbg2_ri = @intCast(u32, 9) - dbg2_rl;
            var dbg2_rs: usize = @intCast(usize, dbg2_ri);
            var dbg2_re: usize = @intCast(usize, 9);
            pal.markerWrite(dbg2_rb[dbg2_rs..dbg2_re]);
            var dbg2_l2: []const u8 = " local="; pal.markerWrite(dbg2_l2);
            var dbg2_lb: [10]u8 = undefined;
            var dbg2_ll = itoa_mod.itoa(local_arr[dbg2_li], dbg2_lb[0..]);
            var dbg2_li2 = @intCast(u32, 9) - dbg2_ll;
            var dbg2_ls: usize = @intCast(usize, dbg2_li2);
            var dbg2_le: usize = @intCast(usize, 9);
            pal.markerWrite(dbg2_lb[dbg2_ls..dbg2_le]);
            var dbg2_nl: []const u8 = "\n"; pal.markerWrite(dbg2_nl);
        }
    }
    dceMarkAllWritten(lir_fn, max_temp, tid_to_pos, written_arr);
    var d4p: []const u8 = "D4:"; pal.markerWrite(d4p);
    var di: usize = @intCast(usize, 0);
    var had: u8 = 0;
     while (di < lir_fn.hoisted_temps.len) : (di += @intCast(usize, 1)) {
         var td = lir_fn.hoisted_temps.items[di];
         if (td.temp_id < @intCast(u32, lir_fn.params.len)) { continue; }
        var tn = nm_mod.nameManglerMintTemp(emitter.mangler, td.temp_id);
        var wf = written_flag[@intCast(usize, di)];
        if (wf == @intCast(u8, 0)) {
            if (td.type_id != type_mod.TYPE_UNDEFINED) {
                pal.markerWrite(tn);
                var d4u: []const u8 = "=UNWRITTEN "; pal.markerWrite(d4u);
                had = @intCast(u8, 1);
            }
        } else if (wf == @intCast(u8, 2)) {
            var d9m: []const u8 = "D9:"; pal.markerWrite(d9m);
            pal.markerWrite(tn);
            var d9e: []const u8 = "="; pal.markerWrite(d9e);
            var wt2 = written_type[@intCast(usize, di)];
            var d9tb: [20]u8 = undefined; var d9tl = itoa_mod.itoa(wt2, d9tb[0..]); var d9ts: usize = @intCast(usize, 19) - @intCast(usize, d9tl); pal.markerWrite(d9tb[d9ts..@intCast(usize, 19)]);
            var d9h: []const u8 = " ht="; pal.markerWrite(d9h);
            var ht2 = lir_fn.hoisted_temps.items[@intCast(usize, di)].type_id;
            var d9hb: [20]u8 = undefined; var d9hl = itoa_mod.itoa(ht2, d9hb[0..]); var d9hs: usize = @intCast(usize, 19) - @intCast(usize, d9hl); pal.markerWrite(d9hb[d9hs..@intCast(usize, 19)]);
            var d9nl: []const u8 = "\n"; pal.markerWrite(d9nl);
            had = @intCast(u8, 1);
         } else {
            var wt = written_type[@intCast(usize, di)];
            var d7m: []const u8 = "D7:"; pal.markerWrite(d7m);
            pal.markerWrite(tn);
            var d7t: []const u8 = "="; pal.markerWriteInt(d7t, wt);
            if (wt != @intCast(u32, 0xFFFFFFFF) and wt != td.type_id) {
                pal.markerWrite(tn);
                var d4d: []const u8 = ":"; pal.markerWrite(d4d);
                var dc = getCTypeName(emitter.registry, emitter.mangler, td.type_id);
                pal.markerWrite(dc);
                var d4a: []const u8 = "->"; pal.markerWrite(d4a);
                var wc = getCTypeName(emitter.registry, emitter.mangler, wt);
                pal.markerWrite(wc);
                var d4m: []const u8 = " MISMATCH "; pal.markerWrite(d4m);
                had = @intCast(u8, 1);
            }
        }
    }
    if (had != @intCast(u8, 0)) {
        var d4n: []const u8 = "\n"; pal.markerWrite(d4n);
    } else {
        var d4ok: []const u8 = "OK\n"; pal.markerWrite(d4ok);
    }

    var i: usize = @intCast(usize, 0);
     while (i < lir_fn.hoisted_temps.len) : (i += @intCast(usize, 1)) {
         var td = lir_fn.hoisted_temps.items[i];
         if (td.temp_id < @intCast(u32, lir_fn.params.len)) { continue; }
         if (emitter.nest_ok != @intCast(u8, 0) and td.temp_id < emitter.nest_max) {
             if (emitter.nest_inl[@intCast(usize, td.temp_id)] == @intCast(u8, 1)) { continue; }
         }
         if (written_flag[@intCast(usize, i)] == @intCast(u8, 3)) { continue; }
         if (emitter.d4_dead[@intCast(usize, i)] == @intCast(u8, 1)) { continue; }
         if (emitter.d4_local[@intCast(usize, i)] == @intCast(u8, 1)) { continue; }
         if (emitter.d4_nodecl[@intCast(usize, i)] == @intCast(u8, 1)) { continue; }
        var eff_type: u32 = td.type_id;
        var wf2 = written_flag[@intCast(usize, i)];
         if (td.type_id == type_mod.TYPE_UNDEFINED or td.type_id == type_mod.TYPE_VOID or td.type_id == type_mod.TYPE_INT_LIT) {
                 if (wf2 == @intCast(u8, 1)) {
                     var wt = written_type[@intCast(usize, i)];
                     if (wt != @intCast(u32, 0xFFFFFFFF) and wt != type_mod.TYPE_VOID) {
                         eff_type = wt;
                     }
                 }
              if (eff_type == @intCast(u32, 1)) {
                  var instb_eh_m: []const u8 = "INSTB:ehd\n"; pal.markerWrite(instb_eh_m);
                  var vfeh_m: []const u8 = "VFLOW:ehdv\n"; pal.markerWrite(vfeh_m);
              }
         } else {
             if (wf2 == @intCast(u8, 1)) {
                 var wt2 = written_type[@intCast(usize, i)];
                 if (wt2 != @intCast(u32, 0xFFFFFFFF) and wt2 != type_mod.TYPE_VOID) {
                     var raw_ty = emitter.registry.types_items[@intCast(usize, td.type_id)];
                     if (raw_ty.kind == type_mod.TypeKind.ptr_type or raw_ty.kind == type_mod.TypeKind.many_ptr_type) {
                         var wt2_ty = emitter.registry.types_items[@intCast(usize, wt2)];
                         if (wt2_ty.kind == type_mod.TypeKind.fn_type) {
                             eff_type = wt2;
                             var dbf_m: []const u8 = "DBGFNPTR:t"; pal.markerWrite(dbf_m);
                             var dbf_b: [10]u8 = undefined;
                             var dbf_l = itoa_mod.itoa(td.temp_id, dbf_b[0..]);
                             var dbf_i = @intCast(u32, 9) - dbf_l;
                             var dbf_s: usize = @intCast(usize, dbf_i);
                             var dbf_e: usize = @intCast(usize, 9);
                             pal.markerWrite(dbf_b[dbf_s..dbf_e]);
                             var dbf_nl: []const u8 = "\n"; pal.markerWrite(dbf_nl);
                         } else if (wt2_ty.kind == type_mod.TypeKind.ptr_type or wt2_ty.kind == type_mod.TypeKind.many_ptr_type) {
                             var wt2_pp = emitter.registry.ptr_items[@intCast(usize, wt2_ty.payload_idx)];
                             var wt2_bt = emitter.registry.types_items[@intCast(usize, wt2_pp.base)];
                             if (wt2_bt.kind == type_mod.TypeKind.fn_type) {
                                 eff_type = wt2;
                                 var dbf2_m: []const u8 = "DBGFNPTR2:t"; pal.markerWrite(dbf2_m);
                                 var dbf2_b: [10]u8 = undefined;
                                 var dbf2_l = itoa_mod.itoa(td.temp_id, dbf2_b[0..]);
                                 var dbf2_i = @intCast(u32, 9) - dbf2_l;
                                 var dbf2_s: usize = @intCast(usize, dbf2_i);
                                 var dbf2_e: usize = @intCast(usize, 9);
                                 pal.markerWrite(dbf2_b[dbf2_s..dbf2_e]);
                                 var dbf2_nl: []const u8 = "\n"; pal.markerWrite(dbf2_nl);
                             }
                         }
                     }
                 }
             }
              if (td.type_id == @intCast(u32, 1)) {
                  var instb_eh_m: []const u8 = "INSTB:ehd\n"; pal.markerWrite(instb_eh_m);
                  var vfeh_m: []const u8 = "VFLOW:ehdd\n"; pal.markerWrite(vfeh_m);
              }
         }
        var ty = emitter.registry.types_items[@intCast(usize, eff_type)];
          var c_type = getCTypeName(emitter.registry, emitter.mangler, eff_type);
          var tn = nm_mod.nameManglerMintTemp(emitter.mangler, td.temp_id);
        var dht: []const u8 = "HT:"; pal.markerWrite(dht);
        pal.markerWrite(tn);
        var dsep3: []const u8 = "("; pal.markerWrite(dsep3);
        var htvb: [10]u8 = undefined; var htvl = itoa_mod.itoa(td.type_id, htvb[0..]); var htvs: usize = @intCast(usize, 9) - @intCast(usize, htvl); pal.markerWrite(htvb[htvs..@intCast(usize, 9)]);
        var htar: []const u8 = "->"; pal.markerWrite(htar);
        var htfb: [10]u8 = undefined; var htfl = itoa_mod.itoa(eff_type, htfb[0..]); var htfs: usize = @intCast(usize, 9) - @intCast(usize, htfl); pal.markerWrite(htfb[htfs..@intCast(usize, 9)]);
        var htwt: []const u8 = ")w"; pal.markerWrite(htwt);
        var htwb: [10]u8 = undefined; var htwl = itoa_mod.itoa(wf2, htwb[0..]); var htws: usize = @intCast(usize, 9) - @intCast(usize, htwl); pal.markerWrite(htwb[htws..@intCast(usize, 9)]);
        var htdc: []const u8 = ":"; pal.markerWrite(htdc);
        pal.markerWrite(tn);
        var dsep: []const u8 = ":"; pal.markerWrite(dsep);
        pal.markerWrite(c_type);
        var dnl: []const u8 = "\n"; pal.markerWrite(dnl);
        var decl_line_before = emitter.writer.line;
        if (eff_type != @intCast(u32, 1)) {
        bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
        bufferedWriterWrite(&emitter.writer, c_type);
        var sp: []const u8 = " ";
        bufferedWriterWrite(&emitter.writer, sp);
         bufferedWriterWrite(&emitter.writer, tn);
           if (written_arr[@intCast(usize, i)] == @intCast(u8, 0)) {
               if (lir_fn.poison_uninit != @intCast(u8, 0)) {
                   poison_arr[@intCast(usize, i)] = @intCast(u8, 1);
                   var sm: []const u8 = ";\n";
                   bufferedWriterWrite(&emitter.writer, sm);
              } else if (type_mod.typeRegistryIsScalarC(emitter.registry, eff_type) == @intCast(u8, 1)) {
                  var sm: []const u8 = " = 0;\n";
                  bufferedWriterWrite(&emitter.writer, sm);
              } else {
                  var sm: []const u8 = " = {0};\n";
                  bufferedWriterWrite(&emitter.writer, sm);
              }
          } else {
              var sm: []const u8 = ";\n";
              bufferedWriterWrite(&emitter.writer, sm);
          }
        } else {
            var mtp_m: []const u8 = "MTP:ti"; pal.markerWrite(mtp_m);
            var mtp_tb: [10]u8 = undefined; var mtp_tl = itoa_mod.itoa(td.temp_id, mtp_tb[0..]); var mtp_ts: usize = @intCast(usize, 9) - @intCast(usize, mtp_tl); pal.markerWrite(mtp_tb[mtp_ts..@intCast(usize, 9)]);
            var mtp_dm: []const u8 = "T"; pal.markerWriteInt(mtp_dm, eff_type);
            var mtp_nl: []const u8 = " "; pal.markerWrite(mtp_nl);
        }
        if (emitter.debug_map != null and td.temp_id < max_temp) {
            debugMapAddSpanRun(emitter, temp_span[@intCast(usize, td.temp_id)], decl_line_before);
        }
     }
    // D11: local-name declarations are part of the function's declaration
    // section, so emit them here (after the hoisted temps, before the
    // zig_poison_fill preamble and every real statement). The name_id dedup is
    // whole-function and was already so in the former body prelude; it keeps at
    // most one C declaration per Z98 name, so moving the declarations to the
    // function top introduces no scope-shadowing collision.
    var dlb_idx: usize = @intCast(usize, 0);
    while (dlb_idx < lir_fn.blocks.len) : (dlb_idx += @intCast(usize, 1)) {
        var dlb = &lir_fn.blocks.items[dlb_idx];
        var dli: usize = @intCast(usize, 0);
        while (dli < dlb.insts.len) : (dli += @intCast(usize, 1)) {
            var dl_inst = dlb.insts.items[dli];
            switch (dl_inst) {
                .decl_local => |dl| {
                    var dl_is_dup: u8 = @intCast(u8, 0);
                    var dl_lc: u32 = @intCast(u32, 0);
                    while (@intCast(usize, dl_lc) < @intCast(usize, emitter.dedup_count)) : (dl_lc += @intCast(u32, 1)) {
                        if (emitter.dedup_names[@intCast(usize, dl_lc)] == dl.name_id) { dl_is_dup = @intCast(u8, 1); break; }
                    }
                    if (dl_is_dup != @intCast(u8, 0)) { var da: []const u8 = "DxA:s\n"; pal.markerWrite(da); continue; }
                    if (isDeadLocalName(emitter, dl.name_id) != @intCast(u8, 0)) { var dld: []const u8 = "DLD:s\n"; pal.markerWrite(dld); continue; }
                    if (emitter.dedup_count >= emitter.dedup_cap) {
                        var nb = @ptrCast([*]u32, alloc_mod.sandAlloc(emitter.persist_alloc, @intCast(usize, emitter.dedup_cap * @intCast(u32, 2)) * @intCast(usize, @sizeOf(u32)), @intCast(usize, 4)) catch unreachable);
                        var ci: u32 = @intCast(u32, 0);
                        while (ci < emitter.dedup_count) : (ci += @intCast(u32, 1)) {
                            nb[@intCast(usize, ci)] = emitter.dedup_names[@intCast(usize, ci)];
                        }
                        emitter.dedup_names = nb;
                        emitter.dedup_cap = emitter.dedup_cap * @intCast(u32, 2);
                    }
                    emitter.dedup_names[@intCast(usize, emitter.dedup_count)] = dl.name_id;
                    emitter.dedup_count += @intCast(u32, 1);
                    var p1m: []const u8 = "P1:t"; pal.markerWrite(p1m);
                    var p1tb: [10]u8 = undefined; var p1tl = itoa_mod.itoa(dl.temp, p1tb[0..]); var p1ts: usize = @intCast(usize, 9) - @intCast(usize, p1tl); pal.markerWrite(p1tb[p1ts..@intCast(usize, 9)]);
                    var p1im: []const u8 = "T"; pal.markerWrite(p1im);
                    var p1ib: [10]u8 = undefined; var p1il = itoa_mod.itoa(@intCast(u32, dl.type_id), p1ib[0..]); var p1is: usize = @intCast(usize, 9) - @intCast(usize, p1il); pal.markerWrite(p1ib[p1is..@intCast(usize, 9)]);
                    var p1nm: []const u8 = "N"; pal.markerWriteInt(p1nm, dl.name_id);
                    var dl_type = getCTypeName(emitter.registry, emitter.mangler, dl.type_id);
                    var vfdl_tm: []const u8 = "VFLOW:dlT"; pal.markerWriteInt(vfdl_tm, dl.type_id);
                    if (dl.type_id == @intCast(u32, 1)) {
                        var t4u_dl_m: []const u8 = "T4U:dl\n"; pal.markerWrite(t4u_dl_m);
                        var instb_ed_m: []const u8 = "INSTB:edl\n"; pal.markerWrite(instb_ed_m);
                    }
                    var dl_name = nm_mod.nameManglerMintLocal(emitter.mangler, dl.name_id, emitter.current_fn_scope);
                    if (dl.type_id != @intCast(u32, 1)) {
                        bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                        bufferedWriterWrite(&emitter.writer, dl_type);
                        var sp1: []const u8 = " ";
                        bufferedWriterWrite(&emitter.writer, sp1);
                        bufferedWriterWrite(&emitter.writer, dl_name);
                        var sm1: []const u8 = ";\n";
                        bufferedWriterWrite(&emitter.writer, sm1);
                    }
                },
                .tail_call => {},
                .va_start => {},
                .va_arg => {},
                .va_end => {},
                .load_bitfield => {},
                .store_bitfield => {},
                else => {},
            }
        }
    }
     if (lir_fn.poison_uninit != @intCast(u8, 0)) {
         var poison_i: usize = @intCast(usize, 0);
         while (poison_i < lir_fn.hoisted_temps.len) : (poison_i += @intCast(usize, 1)) {
             if (poison_arr[@intCast(usize, poison_i)] != @intCast(u8, 0)) {
                 var ptd = lir_fn.hoisted_temps.items[poison_i];
                 var ptn = nm_mod.nameManglerMintTemp(emitter.mangler, ptd.temp_id);
                 var poison_line_before = emitter.writer.line;
                 bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                 var pf0: []const u8 = "zig_poison_fill((void*)&";
                 bufferedWriterWrite(&emitter.writer, pf0);
                 bufferedWriterWrite(&emitter.writer, ptn);
                 var pf1: []const u8 = ", (unsigned int)sizeof ";
                 bufferedWriterWrite(&emitter.writer, pf1);
                 bufferedWriterWrite(&emitter.writer, ptn);
                 var pf2: []const u8 = ");\n";
                 bufferedWriterWrite(&emitter.writer, pf2);
                 if (emitter.debug_map != null and ptd.temp_id < max_temp) {
                     debugMapAddSpanRun(emitter, temp_span[@intCast(usize, ptd.temp_id)], poison_line_before);
                 }
             }
         }
     }
}

// ----- T4b: emitValueExpr recursive renderer + C89 materialization guard -----
//
// The LIR opt pass (T4a) records per-temp `inline_candidate` + expression-tree
// `depth` metadata (Sand-backed, active only during the current function's
// emission window). T4b consumes it at the binary/unary operand render sites:
// a candidate temp whose def shape passes the (h) materialization guard and
// whose consumer is a wired slot is emitted INLINE (its C decl + def statement
// are suppressed by the decl/def gates); everything else renders as the plain
// materialized temp name (NEVER a correctness change).
//
// Guard conditions applied by the EMITTER (rules a-i of the Task-2 design):
//   * consumer slot is a wired site (binary op<19 lhs/rhs, unary operand) -
//     the only families wired in T4b (T4c-T4e extend the resolver);
//   * def C shape is a single `zT_N = <rvalue>;` statement for the supported
//     def kinds below (checked casts, width-wrap-needed results, sat ops,
//     aggregate/optional/fn results and all non-supported kinds stay
//     materialized - chain terminators);
//   * the recorded expression depth <= kEmitNestDepthCap (32). The pass depth
//     is an OVER-count (it counts candidate operands that may not nest), so a
//     temp rejected here is only ever conservatively materialized.
// The renderer asserts its own running recursion depth; any marking/emission
// inconsistency fails loudly instead of overflowing the C parser.

const kEmitNestDepthCap: u32 = 32;


// P6-pre fix: the planned carrier of a FACT-CARRYED int materialization
// (d4_fcar is filled only for `ic.width_bits != 0` consts on TYPE_INT_LIT
// hoisted temps). Bounds-checked; null for Class A bare untyped literals and
// typed consts (no table entry — the 0xFFFFFFFF sentinel).
fn factCarrierOfTemp(emitter: *C89Emitter, temp_id: u32) ?u32 {
    if (temp_id >= emitter.d4_max_temp) return null;
    var pos = emitter.d4_t2p[@intCast(usize, temp_id)];
    if (pos == @intCast(u32, 0xFFFFFFFF)) return null;
    if (pos >= emitter.d4_max_temp) return null;
    var fc = emitter.d4_fcar[@intCast(usize, pos)];
    if (fc == @intCast(u32, 0xFFFFFFFF)) return null;
    return fc;
}

fn nestScalarEffTid(emitter: *C89Emitter, temp_id: u32) u32 {
    var tyid: u32 = @intCast(u32, 0);
    var sg: u8 = @intCast(u8, 0);
    if (getTempEffType(emitter, temp_id, &tyid, &sg) == @intCast(u8, 1)) {
        var ty = emitter.registry.types_items[@intCast(usize, tyid)];
        var k = ty.kind;
        if (type_mod.typeKindIsSignedIntBase(k) != @intCast(u8, 0) or type_mod.typeKindIsUnsignedIntBase(k) != @intCast(u8, 0) or
            k == TypeKind.c_char_type or k == TypeKind.bool_type or
            k == TypeKind.f32_type or k == TypeKind.f64_type or
            k == TypeKind.ptr_type or k == TypeKind.many_ptr_type or k == TypeKind.enum_type or
            k == TypeKind.error_set_type) {
            return tyid;
        }
    }
    // P6-pre fix: a fact-carryed materialization is a scalar of its planned
    // carrier (Class A bare untyped / typed consts have no d4_fcar entry and
    // keep the historical 0xFFFFFFFF non-inlinable result).
    if (factCarrierOfTemp(emitter, temp_id)) |fc| { return fc; }
    return @intCast(u32, 0xFFFFFFFF);
}

fn nestEffCType(emitter: *C89Emitter, temp_id: u32) []const u8 {
    var tid = nestScalarEffTid(emitter, temp_id);
    if (tid == @intCast(u32, 0xFFFFFFFF)) { var e: []const u8 = ""; return e; }
    return getCTypeName(emitter.registry, emitter.mangler, tid);
}

// Result temp id of a def inst (raw temp id; INVALID if the inst has no def
// result). Mirrors the temp extraction of dceResultPos; the shared arm set is
// instSharedResultTemp, plus the nest path's load_global result.
fn nestDefTempId(inst: lir_mod.LirInst) u32 {
    var t = instSharedResultTemp(inst);
    if (t != @intCast(u32, 0xFFFFFFFF)) { return t; }
    switch (inst) {
        .load_global => |lg| { return lg.result; },
        else => { return @intCast(u32, 0xFFFFFFFF); },
    }
}

// (h) materialization-guard instance test: may the def of `result_t` be
// re-expressed as one inline C rvalue by nestEmitDefRvalue? Only these kinds,
// each only in the single-rvalue statement shape the arms produce (checked
// int_cast, sat ops, width-wrap-needed INTWIDTH results, field-write/compound
// shapes and aggregate/non-scalar results are chain-terminators).
fn nestShapeOk(emitter: *C89Emitter, inst: lir_mod.LirInst, result_t: u32) u8 {
    if (nestScalarEffTid(emitter, result_t) == @intCast(u32, 0xFFFFFFFF)) return @intCast(u8, 0);
    switch (inst) {
        .binary => |b| {
            if (b.op >= @intCast(u8, 19)) return @intCast(u8, 0);
            var bwt = getTempTypeByIndex(emitter, b.result);
            if (bwt != @intCast(u32, 0xFFFFFFFF)) {
                if (type_mod.typeRegistryIntNeedsWidthWrap(emitter.registry, bwt) != @intCast(u8, 0)) return @intCast(u8, 0);
            }
            return @intCast(u8, 1);
        },
        .unary => |u| {
            var uwt = getTempTypeByIndex(emitter, u.result);
            if (uwt != @intCast(u32, 0xFFFFFFFF)) {
                if (type_mod.typeRegistryIntNeedsWidthWrap(emitter.registry, uwt) != @intCast(u8, 0)) return @intCast(u8, 0);
            }
            return @intCast(u8, 1);
        },
        .int_cast => |c| {
            if (type_mod.typeRegistryIntNeedsWidthWrap(emitter.registry, c.target) != @intCast(u8, 0)) return @intCast(u8, 0);
            return @intCast(u8, 1);
        },
        .ptr_cast => |pc| { return @intCast(u8, 1); },
        .float_cast => |fc| { return @intCast(u8, 1); },
        .int_to_float => |itf| { return @intCast(u8, 1); },
        .int_to_ptr => |itp| { return @intCast(u8, 1); },
        .ptr_to_int => |pti| { return @intCast(u8, 1); },
        .int_const => |ic| { return @intCast(u8, 1); },
        .bool_const => |bc| { return @intCast(u8, 1); },
        .float_const => |fc| { return @intCast(u8, 1); },
        .enum_const => |ec| { return @intCast(u8, 1); },
        .null_const => |nc| {
            var nct = getTempTypeByIndex(emitter, nc.result);
            if (nct != @intCast(u32, 0xFFFFFFFF)) {
                var nt = emitter.registry.types_items[@intCast(usize, nct)];
                if (nt.kind == type_mod.TypeKind.optional_type) return @intCast(u8, 0);
            }
            return @intCast(u8, 1);
        },
        else => return @intCast(u8, 0),
    }
}

// (wired) - is the single consumer of `t` a T4b-wired value slot (a binary
// op<19 lhs/rhs or unary operand)? Determined from the pass-recorded single
// read location. Everywhere else (calls, stores, ret, branch, casts, ...) is
// NOT wired in T4b - those consumers render the temp by name (materialized).
fn nestConsumerWired(emitter: *C89Emitter, t: u32) u8 {
    var cbb: u32 = @intCast(u32, 0xFFFFFFFF);
    var cii: u32 = @intCast(u32, 0xFFFFFFFF);
    lir_opt_mod.lirOptNestConsLoc(t, &cbb, &cii);
    if (cbb == @intCast(u32, 0xFFFFFFFF)) return @intCast(u8, 0);
    if (cbb >= @intCast(u32, emitter.current_fn.blocks.len)) return @intCast(u8, 0);
    var bb = &emitter.current_fn.blocks.items[@intCast(usize, cbb)];
    if (cii >= @intCast(u32, bb.insts.len)) return @intCast(u8, 0);
    var inst = bb.insts.items[@intCast(usize, cii)];
    switch (inst) {
        .binary => |b| {
            if (b.op >= @intCast(u8, 19)) return @intCast(u8, 0);
            if (b.lhs == t or b.rhs == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .unary => |u| { if (u.operand == t) return @intCast(u8, 1); },
        .int_cast => |c| {
            if (c.value == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .float_cast => |fc| {
            if (fc.value == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .ptr_cast => |pc| {
            if (pc.value == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .int_to_float => |itf| {
            if (itf.value == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .int_to_ptr => |itp| {
            if (itp.value == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .ptr_to_int => |pti| {
            if (pti.value == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .call => |c| {
            if (c.args_count == @intCast(u32, 0)) return @intCast(u8, 0);
            if (t >= c.args_start and t < c.args_start + c.args_count) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .call_direct => |cd_slot| {
            var cd = lir_mod.lirSideGetCallDirect(emitter.current_fn, cd_slot);
            if (cd.args_count == @intCast(u32, 0)) return @intCast(u8, 0);
            if (t >= cd.args_start and t < cd.args_start + cd.args_count) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .tail_call => |tc_slot| {
            var tc = lir_mod.lirSideGetTailCall(emitter.current_fn, tc_slot);
            if (tc.args_count == @intCast(u32, 0)) return @intCast(u8, 0);
            if (t >= tc.args_start and t < tc.args_start + tc.args_count) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .store => |s| {
            if (s.value == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .store_field => |sf| {
            if (sf.value == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .store_local => |sl| {
            if (sl.value == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .store_global => |sg| {
            if (sg.value == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .branch => |b| {
            if (b.cond == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .switch_br => |s| {
            if (s.cond != t) return @intCast(u8, 0);
            // A2/A: the 64-bit lowering reads the condition once per case, so
            // keep it materialized (a 64-bit condition is evaluated once
            // instead of duplicating an inlined expression).
            if (tempIs64BitInt(emitter, s.cond) != @intCast(u8, 0)) return @intCast(u8, 0);
            return @intCast(u8, 1);
        },
        .ret => |v| {
            if (v == t) return @intCast(u8, 1);
            return @intCast(u8, 0);
        },
        .print_val => |pv| {
            if (pv.value != t) return @intCast(u8, 0);
            if (pv.type_id < @intCast(u32, emitter.registry.types_len)) {
                var pvt = emitter.registry.types_items[@intCast(usize, pv.type_id)];
                if (pvt.kind == TypeKind.slice_type) return @intCast(u8, 0);
            }
            return @intCast(u8, 1);
        },
        else => {},
    }
    return @intCast(u8, 0);
}

// Per-function inline-decision computation. Called from emitHoistedDecls after
// the DCE arrays exist and before the decl-emission loop; the decl loop and
// the function-body def walk read `emitter.nest_inl` (temp-id indexed, Sand
// backed, per-function).
fn emitNestCompute(emitter: *C89Emitter, lir_fn: *LirFunction) void {
    emitter.nest_ok = @intCast(u8, 0);
    if (lir_opt_mod.lirOptNestActive() == @intCast(u8, 0)) return;
    var max_temp: u32 = @intCast(u32, 256);
    var hti: usize = @intCast(usize, 0);
    while (hti < lir_fn.hoisted_temps.len) : (hti += @intCast(usize, 1)) {
        var htd = lir_fn.hoisted_temps.items[hti];
        if (htd.temp_id >= max_temp) { max_temp = htd.temp_id + @intCast(u32, 1); }
    }
    var raw_inl = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, max_temp) * @intCast(usize, 1), @intCast(usize, 1)) catch unreachable;
    var inl_arr = @ptrCast([*]u8, raw_inl);
    var z: u32 = @intCast(u32, 0);
    while (z < max_temp) : (z += @intCast(u32, 1)) { inl_arr[@intCast(usize, z)] = @intCast(u8, 0); }
    emitter.nest_max = max_temp;
    emitter.nest_inl = inl_arr;
    var bi: usize = @intCast(usize, 0);
    while (bi < lir_fn.blocks.len) : (bi += @intCast(usize, 1)) {
        var bb = &lir_fn.blocks.items[bi];
        var ii: usize = @intCast(usize, 0);
        while (ii < bb.insts.len) : (ii += @intCast(usize, 1)) {
            var inst = bb.insts.items[ii];
            var t = nestDefTempId(inst);
            if (t == @intCast(u32, 0xFFFFFFFF)) continue;
            if (t >= max_temp) continue;
            if (lir_opt_mod.lirOptNestCandidate(t) == @intCast(u8, 0)) continue;
            if (nestConsumerWired(emitter, t) == @intCast(u8, 0)) continue;
            if (nestShapeOk(emitter, inst, t) == @intCast(u8, 0)) continue;
            if (lir_opt_mod.lirOptNestDepthOf(t) > kEmitNestDepthCap) continue;
            inl_arr[@intCast(usize, t)] = @intCast(u8, 1);
        }
    }
    emitter.nest_ok = @intCast(u8, 1);
}

fn nestFail(emitter: *C89Emitter, msg_s: []const u8) void {
    var parts: [1][]const u8 = [1][]const u8{msg_s};
    var msg = diag_mod.diagnosticBuilderMakeMsg(emitter.interner, &parts[0], @intCast(u32, 1));
    diag_mod.diagnosticCollectorAdd(emitter.diag, @intCast(u8, 0), @intCast(u16, @enumToInt(diag_mod.ErrorCode.ERR_9001_ICE)), @intCast(u32, 0), @intCast(u32, 0), @intCast(u32, 0), msg);
    diag_mod.diagnosticCollectorFlushAndExit(emitter.diag, @intCast(u32, 3));
}

// MANDATORY renderer depth assert: any inline chain deeper than the cap means
// the pass marking and the renderer disagree; fail loudly rather than emit C
// the C89 parser would reject.
fn emitValueExpr(emitter: *C89Emitter, temp_id: u32, depth: u32) void {
    if (emitter.nest_ok == @intCast(u8, 0)) {
        var nm = resolveTempName(emitter, temp_id);
        bufferedWriterWrite(&emitter.writer, nm);
        return;
    }
    if (temp_id >= emitter.nest_max) {
        var nm2 = resolveTempName(emitter, temp_id);
        bufferedWriterWrite(&emitter.writer, nm2);
        return;
    }
    if (emitter.nest_inl[@intCast(usize, temp_id)] == @intCast(u8, 0)) {
        var nm3 = resolveTempName(emitter, temp_id);
        bufferedWriterWrite(&emitter.writer, nm3);
        return;
    }
    if (depth + @intCast(u32, 1) > kEmitNestDepthCap) {
        var dm: []const u8 = "internal: emitValueExpr nesting depth cap exceeded (T4b invariant broken)";
        nestFail(emitter, dm);
    }
    var dfbb: u32 = @intCast(u32, 0xFFFFFFFF);
    var dfii: u32 = @intCast(u32, 0xFFFFFFFF);
    lir_opt_mod.lirOptNestDefLoc(temp_id, &dfbb, &dfii);
    if (dfbb == @intCast(u32, 0xFFFFFFFF) or dfbb >= @intCast(u32, emitter.current_fn.blocks.len)) {
        var dm2: []const u8 = "internal: emitValueExpr def locator missing (T4b invariant broken)";
        nestFail(emitter, dm2);
    }
    var bb = &emitter.current_fn.blocks.items[@intCast(usize, dfbb)];
    if (dfii >= @intCast(u32, bb.insts.len)) {
        var dm3: []const u8 = "internal: emitValueExpr def inst out of range (T4b invariant broken)";
        nestFail(emitter, dm3);
    }
    var definst = bb.insts.items[@intCast(usize, dfii)];
    var ctype = nestEffCType(emitter, temp_id);
    var lp1: []const u8 = "(";
    bufferedWriterWrite(&emitter.writer, lp1);
    bufferedWriterWrite(&emitter.writer, ctype);
    var rp1: []const u8 = ")(";
    bufferedWriterWrite(&emitter.writer, rp1);
    nestEmitDefRvalue(emitter, definst, depth + @intCast(u32, 1), dfbb, dfii);
    var rp2: []const u8 = ")";
    bufferedWriterWrite(&emitter.writer, rp2);
}

fn nestEmitDefRvalue(emitter: *C89Emitter, inst: lir_mod.LirInst, depth: u32, def_bb: u32, def_ii: u32) void {
    switch (inst) {
        .binary => |b| { nestEmitBinExpr(emitter, b.op, b.lhs, b.rhs, b.result, b.result_type, b.is_signed, depth, def_bb, def_ii); },
        .unary => |u| { emitUnaryRvalue(emitter, u.op, u.operand, u.result, depth); },
        .int_cast => |c| {
            var ctype = getCTypeName(emitter.registry, emitter.mangler, c.target);
            emitCastRvalue(emitter, ctype, c.value, depth, "");
        },
        .ptr_cast => |pc| {
            var ctype = getCTypeName(emitter.registry, emitter.mangler, pc.target);
            var pc_mid: []const u8 = "";
            if (castNeedsIntBridge(emitter, pc.target, hoistedTypeOf(emitter, pc.value))) { pc_mid = "(unsigned int)"; }
            emitCastRvalue(emitter, ctype, pc.value, depth, pc_mid);
        },
        .float_cast => |fc| {
            var ctype = getCTypeName(emitter.registry, emitter.mangler, fc.target);
            emitCastRvalue(emitter, ctype, fc.value, depth, "");
        },
        .int_to_float => |itf| {
            var ctype = getCTypeName(emitter.registry, emitter.mangler, itf.target);
            emitCastRvalue(emitter, ctype, itf.value, depth, "");
        },
        .int_to_ptr => |itp| {
            var ctype = getCTypeName(emitter.registry, emitter.mangler, itp.target);
            emitCastRvalue(emitter, ctype, itp.value, depth, "(unsigned int)");
        },
        .ptr_to_int => |pti| {
            var ctype = getCTypeName(emitter.registry, emitter.mangler, type_mod.TYPE_USIZE);
            emitCastRvalue(emitter, ctype, pti.value, depth, "");
        },
        .int_const => |ic| {
            var ic_ht = hoistedTypeOf(emitter, ic.result);
            var ic_tid = planConstCarrierAt(emitter, @intCast(usize, def_bb), @intCast(usize, def_ii), ic_ht);
            writeIntConstRvalue(emitter, ic.value, ic_tid, "");
        },
        .bool_const => |bc| {
            if (bc.value != @intCast(u8, 0)) {
                var s: []const u8 = "1";
                bufferedWriterWrite(&emitter.writer, s);
            } else {
                var s: []const u8 = "0";
                bufferedWriterWrite(&emitter.writer, s);
            }
        },
        .float_const => |fc| {
            var buf: [64]u8 = undefined;
            var fb = format_mod.formatF64(fc.value, buf[0..], 64);
            bufferedWriterWrite(&emitter.writer, fb);
        },
        .enum_const => |ec| {
            var e_name = getCTypeName(emitter.registry, emitter.mangler, ec.type_id);
            bufferedWriterWrite(&emitter.writer, e_name);
            var us: []const u8 = "_";
            bufferedWriterWrite(&emitter.writer, us);
            var mem_name = interner_mod.stringInternerGet(emitter.interner, ec.member_name_id);
            bufferedWriterWrite(&emitter.writer, mem_name);
        },
        .null_const => |nc| {
            var nct = getTempTypeByIndex(emitter, nc.result);
            if (nct != @intCast(u32, 0xFFFFFFFF) and emitter.registry.types_items[@intCast(usize, nct)].kind == type_mod.TypeKind.null_type) {
                var s: []const u8 = "0";
                bufferedWriterWrite(&emitter.writer, s);
            } else {
                var s: []const u8 = "NULL";
                bufferedWriterWrite(&emitter.writer, s);
            }
        },
        else => {},
    }
}

// Rvalue-only mirror of the .binary def arm (single `result = <rvalue>;`
// statement shape). Width-wrap-needed results and sat ops are excluded at
// decision time, so only the plain two paths are reached. P6: the operation's
// semantic type is carried on the inst (`res_type`/`res_signed`, recorded at
// lowering) — the emit-time `getTempTypeInfo` re-derivation is gone.
fn nestEmitBinExpr(emitter: *C89Emitter, op: u8, lhs_t: u32, rhs_t: u32, res_t: u32, res_type: u32, res_signed: u8, depth: u32, def_bb: usize, def_ii: usize) void {
    var sp: []const u8 = " ";
    if (op >= @intCast(u8, 16)) {
        var wty: u32 = res_type;
        var wsg: u8 = res_signed;
        if (wsg != @intCast(u8, 0)) {
            var o1: []const u8 = "("; bufferedWriterWrite(&emitter.writer, o1);
            var ct = getCTypeName(emitter.registry, emitter.mangler, wty);
            bufferedWriterWrite(&emitter.writer, ct);
            var o2: []const u8 = ")(("; bufferedWriterWrite(&emitter.writer, o2);
            var ut = getUnsignedCTypeName(emitter.registry, emitter.mangler, wty);
            bufferedWriterWrite(&emitter.writer, ut);
            var o3: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, o3);
            emitValueExpr(emitter, lhs_t, depth);
            bufferedWriterWrite(&emitter.writer, sp);
            var wop = getBinOpStr(op);
            bufferedWriterWrite(&emitter.writer, wop);
            bufferedWriterWrite(&emitter.writer, sp);
            var o3c: []const u8 = "("; bufferedWriterWrite(&emitter.writer, o3c);
            bufferedWriterWrite(&emitter.writer, ut);
            var o3b: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, o3b);
            emitValueExpr(emitter, rhs_t, depth);
            var o4: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, o4);
        } else {
            emitValueExpr(emitter, lhs_t, depth);
            bufferedWriterWrite(&emitter.writer, sp);
            var wop = getBinOpStr(op);
            bufferedWriterWrite(&emitter.writer, wop);
            bufferedWriterWrite(&emitter.writer, sp);
            emitValueExpr(emitter, rhs_t, depth);
        }
        return;
    }
    var lhs_is_tag: u8 = @intCast(u8, 0);
    var rhs_is_tag: u8 = @intCast(u8, 0);
    if (op == @intCast(u8, 10) or op == @intCast(u8, 11)) {
        var lty = getTempTypeByIndex(emitter, lhs_t);
        if (lty != @intCast(u32, 0xFFFFFFFF)) {
            var lt = emitter.registry.types_items[@intCast(usize, lty)];
            if (lt.kind == type_mod.TypeKind.tagged_union_type) { lhs_is_tag = @intCast(u8, 1); }
        }
        var rty = getTempTypeByIndex(emitter, rhs_t);
        if (rty != @intCast(u32, 0xFFFFFFFF)) {
            var rt = emitter.registry.types_items[@intCast(usize, rty)];
            if (rt.kind == type_mod.TypeKind.tagged_union_type) { rhs_is_tag = @intCast(u8, 1); }
        }
    }
    var lhs_name = resolveTempName(emitter, lhs_t);
    var rhs_name = resolveTempName(emitter, rhs_t);
    emitBinRvalueText(emitter, op, lhs_t, rhs_t, lhs_name, rhs_name, depth, lhs_is_tag, rhs_is_tag, def_bb, def_ii);
}

// D7-7: the shared binary operand text (width casts, shift-operand
// parenthesization, tagged-union `.tag` suffix). The def arm writes its
// `result = ` lead first; the nested rvalue path writes the text alone.
fn emitBinRvalueText(emitter: *C89Emitter, op: u8, lhs_t: u32, rhs_t: u32, lhs_name: []const u8, rhs_name: []const u8, depth: u32, lhs_is_tag: u8, rhs_is_tag: u8, def_bb: usize, def_ii: usize) void {
    var sp: []const u8 = " ";
    var op_str = getBinOpStr(op);
    var is_shift_op: u8 = @intCast(u8, 0);
    if (op == @intCast(u8, 8) or op == @intCast(u8, 9)) { is_shift_op = @intCast(u8, 1); }
    var lhs_paren: u8 = @intCast(u8, 0);
    if (is_shift_op != @intCast(u8, 0) and !isAtomicCOperand(lhs_name)) { lhs_paren = @intCast(u8, 1); }
    var rhs_paren: u8 = @intCast(u8, 0);
    if (is_shift_op != @intCast(u8, 0) and !isAtomicCOperand(rhs_name)) { rhs_paren = @intCast(u8, 1); }
    var lhs_cast: []const u8 = "";
    var rhs_cast: []const u8 = "";
    if (op >= @intCast(u8, 10)) {
        // P11: the direction is the PLANNED side-table state (`planUacSideAt`);
        // the cast-name minting glue (`getTempEffType` temp→type resolution +
        // `getCTypeName`) is unchanged spelling.
        var l_tyid: u32 = @intCast(u32, 0);
        var r_tyid: u32 = @intCast(u32, 0);
        var l_sg: u8 = @intCast(u8, 0);
        var r_sg: u8 = @intCast(u8, 0);
        _ = getTempEffType(emitter, lhs_t, &l_tyid, &l_sg);
        _ = getTempEffType(emitter, rhs_t, &r_tyid, &r_sg);
        var prom_side = planUacSideAt(emitter, def_bb, def_ii);
        if (prom_side == @intCast(u8, 0)) {
            lhs_cast = getCTypeName(emitter.registry, emitter.mangler, r_tyid);
        } else if (prom_side == @intCast(u8, 1)) {
            rhs_cast = getCTypeName(emitter.registry, emitter.mangler, l_tyid);
        }
    }
    if (lhs_cast.len != @intCast(usize, 0)) {
        var lc0: []const u8 = "("; bufferedWriterWrite(&emitter.writer, lc0);
        bufferedWriterWrite(&emitter.writer, lhs_cast);
        var lc1: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, lc1);
    }
    if (lhs_paren != @intCast(u8, 0)) {
        var lp: []const u8 = "(";
        bufferedWriterWrite(&emitter.writer, lp);
    }
    emitValueExpr(emitter, lhs_t, depth);
    if (lhs_is_tag != @intCast(u8, 0)) {
        var tag_s: []const u8 = ".tag";
        bufferedWriterWrite(&emitter.writer, tag_s);
    }
    if (lhs_paren != @intCast(u8, 0)) {
        var rp: []const u8 = ")";
        bufferedWriterWrite(&emitter.writer, rp);
    }
    bufferedWriterWrite(&emitter.writer, sp);
    bufferedWriterWrite(&emitter.writer, op_str);
    bufferedWriterWrite(&emitter.writer, sp);
    if (rhs_cast.len != @intCast(usize, 0)) {
        var rc0: []const u8 = "("; bufferedWriterWrite(&emitter.writer, rc0);
        bufferedWriterWrite(&emitter.writer, rhs_cast);
        var rc1: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, rc1);
    }
    if (rhs_paren != @intCast(u8, 0)) {
        var rp2: []const u8 = "(";
        bufferedWriterWrite(&emitter.writer, rp2);
    }
    emitValueExpr(emitter, rhs_t, depth);
    if (rhs_is_tag != @intCast(u8, 0)) {
        var tag_s: []const u8 = ".tag";
        bufferedWriterWrite(&emitter.writer, tag_s);
    }
    if (rhs_paren != @intCast(u8, 0)) {
        var rp3: []const u8 = ")";
        bufferedWriterWrite(&emitter.writer, rp3);
    }
}

// Rvalue-only mirror of the .unary def arm (single `result = <rvalue>;`
// statement shape; width-wrap-needed results excluded at decision time).
// P6: the semantic type is the recorded result temp type (a pure record read —
// the old `getTempTypeInfo` cross-temp re-derivation chain is deleted).
fn emitUnaryRvalue(emitter: *C89Emitter, op: u8, operand_t: u32, res_t: u32, depth: u32) void {
    if (op == @intCast(u8, 3)) {
        var wty: u32 = @intCast(u32, 0);
        var wsg: u8 = @intCast(u8, 0);
        var w_resolved = hoistedTypeOf(emitter, res_t);
        if (w_resolved != @intCast(u32, 0)) {
            wty = w_resolved;
            wsg = type_mod.typeKindIsSignedIntBase(emitter.registry.types_items[@intCast(usize, w_resolved)].kind);
        }
        if (wsg != @intCast(u8, 0)) {
            var o1: []const u8 = "("; bufferedWriterWrite(&emitter.writer, o1);
            var ct = getCTypeName(emitter.registry, emitter.mangler, wty);
            bufferedWriterWrite(&emitter.writer, ct);
            var o2: []const u8 = ")(0u - ("; bufferedWriterWrite(&emitter.writer, o2);
            var ut = getUnsignedCTypeName(emitter.registry, emitter.mangler, wty);
            bufferedWriterWrite(&emitter.writer, ut);
            var o3: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, o3);
            emitValueExpr(emitter, operand_t, depth);
            var o4: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, o4);
        } else {
            var op_str = getUnOpStr(op);
            bufferedWriterWrite(&emitter.writer, op_str);
            emitValueExpr(emitter, operand_t, depth);
        }
        return;
    }
    var op_str = getUnOpStr(op);
    bufferedWriterWrite(&emitter.writer, op_str);
    emitValueExpr(emitter, operand_t, depth);
}

// D6-2: the shared signed/width/mask/min-literal fold that renders one integer
// constant. `prefix` is the already-selected assignment lead (`" = "` for a
// plain value, `".tag = "` for a tagged-union discriminant); the nested rvalue
// path passes an empty prefix.
fn writeIntConstRvalue(emitter: *C89Emitter, value: u64, temp_type_id: u32, prefix: []const u8) void {
    var ib: [32]u8 = undefined;
    if (prefix.len != @intCast(usize, 0)) { bufferedWriterWrite(&emitter.writer, prefix); }
    var ict_bty = emitter.registry.types_items[@intCast(usize, temp_type_id)];
    var is_signed: u8 = @intCast(u8, 0);
    var width_bits: u32 = @intCast(u32, 32);
    if (type_mod.typeKindIsSignedIntBase(ict_bty.kind) != @intCast(u8, 0)) {
        is_signed = @intCast(u8, 1);
    }
    if (ict_bty.kind == type_mod.TypeKind.enum_type and type_mod.typeRegistryIntIsSigned(emitter.registry, temp_type_id)) {
        is_signed = @intCast(u8, 1);
    }
    if (ict_bty.kind == type_mod.TypeKind.arb_uint_type or ict_bty.kind == type_mod.TypeKind.arb_int_type) {
        width_bits = @intCast(u32, type_mod.typeRegistryIntWidthBits(emitter.registry, temp_type_id));
    } else if (ict_bty.kind == type_mod.TypeKind.enum_type) {
        width_bits = @intCast(u32, type_mod.typeRegistryIntWidthBits(emitter.registry, temp_type_id));
    } else {
        width_bits = @intCast(u32, ict_bty.size * @intCast(u32, 8));
    }
    var neg_magnitude: u8 = @intCast(u8, 0);
    if (is_signed != @intCast(u8, 0)) {
        var masked = value;
        if (width_bits < @intCast(u32, 64)) {
            var wbm = (@intCast(u64, 1) << @intCast(u64, width_bits)) - @intCast(u64, 1);
            masked = masked & wbm;
        }
        var sb = @intCast(u8, width_bits - @intCast(u32, 1));
        var sign_bit = @intCast(u64, 1) << @intCast(u64, sb);
        if ((masked & sign_bit) != @intCast(u64, 0)) {
            var magnitude: u64 = undefined;
            if (width_bits < @intCast(u32, 64)) {
                var wbm2 = @intCast(u64, 1) << @intCast(u64, width_bits);
                magnitude = wbm2 - masked;
            } else {
                magnitude = @intCast(u64, 0) -% masked;
            }
            neg_magnitude = @intCast(u8, 1);
            if (!writeMinSignedIntLiteral(emitter, temp_type_id, width_bits, magnitude)) {
                var cname = getCTypeName(emitter.registry, emitter.mangler, temp_type_id);
                var lp: []const u8 = "(";
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, cname);
                var rp: []const u8 = ")-";
                bufferedWriterWrite(&emitter.writer, rp);
                var il = itoa_mod.itoa64(magnitude, ib[0..]);
                var is_idx = @intCast(u32, @intCast(u32, 31) - il);
                var is_start: usize = @intCast(usize, is_idx);
                var is_end: usize = @intCast(usize, 31);
                var wide_neg = intConstLitNegNeedsI64Macro(magnitude);
                if (wide_neg) { var wp: []const u8 = "Z98_I64_C("; bufferedWriterWrite(&emitter.writer, wp); }
                bufferedWriterWrite(&emitter.writer, ib[is_start..is_end]);
                if (wide_neg) { var wc: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, wc); }
            }
        }
    }
    if (neg_magnitude == @intCast(u8, 0)) {
        var il = itoa_mod.itoa64(value, ib[0..]);
        var is_idx = @intCast(u32, @intCast(u32, 31) - il);
        var is_start: usize = @intCast(usize, is_idx);
        var is_end: usize = @intCast(usize, 31);
        var wide_uns = intConstLitNeedsU64Macro(value);
        if (wide_uns) { var wp: []const u8 = "Z98_U64_C("; bufferedWriterWrite(&emitter.writer, wp); }
        bufferedWriterWrite(&emitter.writer, ib[is_start..is_end]);
        if (wide_uns) {
            var wc: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, wc);
        } else if (intConstLitNeedsUSuffix(value)) {
            var usuf: []const u8 = "u"; bufferedWriterWrite(&emitter.writer, usuf);
        }
    }
}

// F1: render one switch case value in the spelling the condition type needs.
// Unsigned and non-negative signed values keep the existing decimal output
// byte-for-byte; a negative signed value is a signed decimal literal in a
// 32-bit `switch` label and a token-paste-safe signed 64-bit literal in the
// if/else chain.
fn writeSwitchCaseLabel(emitter: *C89Emitter, value: u64, cond_tid: u32) void {
    var sbuf: [24]u8 = undefined;
    var width = switchCondWidthBits(emitter, cond_tid);
    var carrier64 = type_mod.typeRegistryIntCarrierIs64(emitter.registry, cond_tid);
    if (switchCondIsSigned(emitter, cond_tid) == @intCast(u8, 0)) {
        if (carrier64) { writeIntConstRvalue(emitter, value, cond_tid, ""); return; }
        var vl = itoa_mod.itoa64(value, sbuf[0..]);
        var vs = @intCast(usize, @intCast(u32, sbuf.len) - @intCast(u32, 1) - vl);
        var vsl = sbuf[vs .. @intCast(usize, @intCast(u32, sbuf.len) - @intCast(u32, 1))];
        bufferedWriterWrite(&emitter.writer, vsl);
        return;
    }
    if (width < @intCast(u32, 64)) {
        if (carrier64) { writeIntConstRvalue(emitter, value, cond_tid, ""); return; }
        var wmask = (@intCast(u64, 1) << @intCast(u64, width)) - @intCast(u64, 1);
        var masked = value & wmask;
        var sb = @intCast(u8, width - @intCast(u32, 1));
        var sign_bit = @intCast(u64, 1) << @intCast(u64, sb);
        if ((masked & sign_bit) != @intCast(u64, 0)) {
            var magnitude = (@intCast(u64, 1) << @intCast(u64, width)) - masked;
            // F2 fix round 1: `-2147483648` is not a portable C89 int constant;
            // spell the i32 minimum as `(-2147483647 - 1)`.
            if (width == @intCast(u32, 32) and magnitude == @intCast(u64, 0x80000000)) {
                var min_lbl: []const u8 = "(-2147483647 - 1)";
                bufferedWriterWrite(&emitter.writer, min_lbl);
                return;
            }
            var minus: []const u8 = "-";
            bufferedWriterWrite(&emitter.writer, minus);
            var vl = itoa_mod.itoa64(magnitude, sbuf[0..]);
            var vs = @intCast(usize, @intCast(u32, sbuf.len) - @intCast(u32, 1) - vl);
            var vsl = sbuf[vs .. @intCast(usize, @intCast(u32, sbuf.len) - @intCast(u32, 1))];
            bufferedWriterWrite(&emitter.writer, vsl);
            return;
        }
        var vl = itoa_mod.itoa64(value, sbuf[0..]);
        var vs = @intCast(usize, @intCast(u32, sbuf.len) - @intCast(u32, 1) - vl);
        var vsl = sbuf[vs .. @intCast(usize, @intCast(u32, sbuf.len) - @intCast(u32, 1))];
        bufferedWriterWrite(&emitter.writer, vsl);
        return;
    }
    var sign_bit64: u64 = @intCast(u64, 0x8000000000000000);
    if ((value & sign_bit64) == @intCast(u64, 0)) { writeIntConstRvalue(emitter, value, cond_tid, ""); return; }
    if (value == sign_bit64) {
        var min_lit: []const u8 = "Z98_I64_MIN";
        bufferedWriterWrite(&emitter.writer, min_lit);
        return;
    }
    var magnitude = @intCast(u64, 0) -% value;
    var pfx: []const u8 = "(-Z98_I64_C(";
    bufferedWriterWrite(&emitter.writer, pfx);
    var vl = itoa_mod.itoa64(magnitude, sbuf[0..]);
    var vs = @intCast(usize, @intCast(u32, sbuf.len) - @intCast(u32, 1) - vl);
    var vsl = sbuf[vs .. @intCast(usize, @intCast(u32, sbuf.len) - @intCast(u32, 1))];
    bufferedWriterWrite(&emitter.writer, vsl);
    var sfx: []const u8 = "))";
    bufferedWriterWrite(&emitter.writer, sfx);
}

fn arrLoopDeclSigned(len: u32) []const u8 {
    if (len == @intCast(u32, 0)) { var s: []const u8 = "    int _i = 0;\n"; return s; }
    var s: []const u8 = "    unsigned int _i = 0;\n"; return s;
}

fn arrLoopDeclSignedK(len: u32) []const u8 {
    if (len == @intCast(u32, 0)) { var s: []const u8 = "    int _k = 0;\n"; return s; }
    var s: []const u8 = "    unsigned int _k = 0;\n"; return s;
}

fn arrLoopDeclOpenSigned(len: u32) []const u8 {
    if (len == @intCast(u32, 0)) { var s: []const u8 = "{\n    int _i = 0;\n    while (_i < "; return s; }
    var s: []const u8 = "{\n    unsigned int _i = 0;\n    while (_i < "; return s;
}

// F9a/F10: the C source representation of an array-copy source. A stored
// array takes its address (`&src`); a C-adjusted array parameter and a decayed
// element pointer are both already addressless (`src`, no `&`); a
// pointer-to-array dereference reads through the pointer (`src` for
// nested/byte copies, `(*src)[_i]` for scalar elements). Unknown or
// shape-mismatched sources are `.invalid`: the shared dispatchers fail closed
// with ERR_9001_ICE instead of guessing `.stored`.
const ArrayCopySourceForm = enum(u8) { stored, no_address, deref, invalid };

fn tempIsCurrentFnParam(emitter: *C89Emitter, temp_id: u32) bool {
    var pi: usize = @intCast(usize, 0);
    while (pi < emitter.current_fn.params.len) : (pi += @intCast(usize, 1)) {
        if (emitter.current_fn.params.items[pi].temp_id == temp_id) return true;
    }
    return false;
}

fn arrayTypesSameShape(reg: *TypeRegistry, a_tid: u32, b_tid: u32) bool {
    if (!typeIsPlainArray(reg, a_tid) or !typeIsPlainArray(reg, b_tid)) return false;
    var ap = reg.array_items[@intCast(usize, reg.types_items[@intCast(usize, a_tid)].payload_idx)];
    var bp = reg.array_items[@intCast(usize, reg.types_items[@intCast(usize, b_tid)].payload_idx)];
    return ap.elem == bp.elem and ap.length == bp.length;
}

// The one pointer/many-pointer -> pointee-array classifier. Direct arrays are
// not pointers and return 0; invalid/out-of-range ids also return 0.
fn ptrPointeeIfArray(emitter: *C89Emitter, tid: u32) u32 {
    if (tid == @intCast(u32, 0xFFFFFFFF) or tid == type_mod.TYPE_UNDEFINED or tid == type_mod.TYPE_VOID) return @intCast(u32, 0);
    if (@intCast(usize, tid) >= emitter.registry.types_len) return @intCast(u32, 0);
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    if (ty.kind != type_mod.TypeKind.ptr_type and ty.kind != type_mod.TypeKind.many_ptr_type) return @intCast(u32, 0);
    var pbase = emitter.registry.ptr_items[@intCast(usize, ty.payload_idx)].base;
    if (typeIsPlainArray(emitter.registry, pbase)) return pbase;
    return @intCast(u32, 0);
}

// The array value represented by a temp: the array itself, or the pointee of
// a pointer/many-pointer to an array. 0 when the temp is not an array value.
fn arrayValueShapeOfTemp(emitter: *C89Emitter, temp_id: u32) u32 {
    var stid = hoistedTypeOf(emitter, temp_id);
    if (typeIsPlainArray(emitter.registry, stid)) return stid;
    return ptrPointeeIfArray(emitter, stid);
}

// The one source-form authority. Accepts exactly an array temp of the required
// shape or a pointer/many-pointer temp whose pointee is that shape. Adjusted
// C array parameters are identified by `current_fn.params` temp identity (1D
// and nested), never by C spelling.
fn arraySourceFormForTemp(emitter: *C89Emitter, tid: u32, temp_id: u32) ArrayCopySourceForm {
    if (!typeIsPlainArray(emitter.registry, tid)) return .invalid;
    var stid = hoistedTypeOf(emitter, temp_id);
    if (stid == @intCast(u32, 0xFFFFFFFF) or stid == type_mod.TYPE_UNDEFINED or stid == type_mod.TYPE_VOID) return .invalid;
    if (@intCast(usize, stid) >= emitter.registry.types_len) return .invalid;
    var sty = emitter.registry.types_items[@intCast(usize, stid)];
    if (sty.kind == type_mod.TypeKind.array_type) {
        if (!arrayTypesSameShape(emitter.registry, stid, tid)) return .invalid;
        if (tempIsCurrentFnParam(emitter, temp_id)) return .no_address;
        return .stored;
    }
    if (sty.kind == type_mod.TypeKind.ptr_type or sty.kind == type_mod.TypeKind.many_ptr_type) {
        var pbase = emitter.registry.ptr_items[@intCast(usize, sty.payload_idx)].base;
        if (arrayTypesSameShape(emitter.registry, pbase, tid)) return .deref;
        // A decayed array value is a pointer to its element type. For a
        // scalar-element destination that is the same C spelling as an
        // adjusted array parameter (`src[_i]` / `(unsigned char*)src`), and it
        // is the pre-F10 representation of values such as `var p = s.f;`.
        var dap = emitter.registry.array_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, tid)].payload_idx)];
        if (!typeIsPlainArray(emitter.registry, dap.elem) and pbase == dap.elem) return .no_address;
        return .invalid;
    }
    return .invalid;
}

const ArrayCopyPreflight = enum(u8) { ok, not_array_value, shape_mismatch, invalid_form };

// One shared array-copy preflight for every sink: source-array shape, required
// destination shape, and the address form. Callers map a non-`.ok` result to
// their own sink-specific ICE message; valid inputs keep their sink-specific
// destination spelling and copy loop.
fn resolveArrayCopyForm(emitter: *C89Emitter, dst_tid: u32, src_temp: u32, form_out: *ArrayCopySourceForm) ArrayCopyPreflight {
    var shape = arrayValueShapeOfTemp(emitter, src_temp);
    if (shape == @intCast(u32, 0)) return .not_array_value;
    if (!arrayTypesSameShape(emitter.registry, shape, dst_tid)) return .shape_mismatch;
    var form = arraySourceFormForTemp(emitter, dst_tid, src_temp);
    if (form == .invalid) return .invalid_form;
    form_out.* = form;
    return .ok;
}

// Shared array-field/index designator store for `.assign_field` and
// `.store_field`. The caller resolves the designator spelling; this helper owns
// the array source preflight and the forced-byte copy. Every non-array source
// fails closed; there is no silent zero-fill fallback. `emit_stmt` preserves
// `.assign_field`'s historical standalone designator statement; `.store_field`
// passes false.
fn emitArrayDesignatorStore(emitter: *C89Emitter, dst: []const u8, dst_tid: u32, src: []const u8, src_temp: u32, idx_name: []const u8, emit_stmt: bool, ice_not_array: []const u8, ice_shape: []const u8, ice_form: []const u8) void {
    var form: ArrayCopySourceForm = .invalid;
    var pre = resolveArrayCopyForm(emitter, dst_tid, src_temp, &form);
    if (pre != .ok) {
        var msg: []const u8 = ice_form;
        if (pre == .not_array_value) {
            msg = ice_not_array;
        } else if (pre == .shape_mismatch) {
            msg = ice_shape;
        }
        emitArrayCopyIce(emitter, msg);
        return;
    }
    if (emit_stmt) {
        bufferedWriterWrite(&emitter.writer, dst);
        var ads_semi: []const u8 = ";\n";
        bufferedWriterWrite(&emitter.writer, ads_semi);
    }
    emitArrayForcedByteCopy(emitter, dst_tid, dst, src, form, idx_name);
}

fn emitArrayCopyIce(emitter: *C89Emitter, msg_s: []const u8) void {
    var parts: [1][]const u8 = [1][]const u8{msg_s};
    var msg = diag_mod.diagnosticBuilderMakeMsg(emitter.interner, &parts[0], @intCast(u32, 1));
    diag_mod.diagnosticCollectorAdd(emitter.diag, @intCast(u8, 0), @intCast(u16, @enumToInt(diag_mod.ErrorCode.ERR_9001_ICE)), @intCast(u32, 0), @intCast(u32, 0), @intCast(u32, 0), msg);
    diag_mod.diagnosticCollectorFlushAndExit(emitter.diag, @intCast(u32, 3));
}

// D7-3: the scalar element copy loop. `idx_name` is "_i" for the modern sinks
// or "_j" for the legacy field/index byte sinks (spelling-only difference).
fn emitArrayCopyLoop(writer: *BufferedWriter, indent_val: u32, dst: []const u8, src: []const u8, len: u32, form: ArrayCopySourceForm, idx_name: []const u8) void {
    bufferedWriterWriteIndent(writer, indent_val);
    var ac_ob: []const u8 = "{\n";
    bufferedWriterWrite(writer, ac_ob);
    if (idx_name.len == @intCast(usize, 2) and idx_name[1] == @intCast(u8, 'j')) {
        var ac_zj: []const u8 = "    unsigned int _j = 0;\n    while (_j < ";
        bufferedWriterWrite(writer, ac_zj);
    } else {
        var ac_zi = arrLoopDeclSigned(len);
        bufferedWriterWrite(writer, ac_zi);
        var ac_zw: []const u8 = "    while (_i < ";
        bufferedWriterWrite(writer, ac_zw);
    }
    bfWriteU32(writer, len);
    var ac_mid: []const u8 = ") {\n        ";
    bufferedWriterWrite(writer, ac_mid);
    bufferedWriterWrite(writer, dst);
    var ac_lb: []const u8 = "[";
    bufferedWriterWrite(writer, ac_lb);
    bufferedWriterWrite(writer, idx_name);
    var ac_eq: []const u8 = "] = ";
    bufferedWriterWrite(writer, ac_eq);
    if (form == .deref) { var ac_op: []const u8 = "(*"; bufferedWriterWrite(writer, ac_op); }
    bufferedWriterWrite(writer, src);
    if (form == .deref) { var ac_cp: []const u8 = ")"; bufferedWriterWrite(writer, ac_cp); }
    var ac_lb2: []const u8 = "[";
    bufferedWriterWrite(writer, ac_lb2);
    bufferedWriterWrite(writer, idx_name);
    var ac_end: []const u8 = "];\n        ";
    bufferedWriterWrite(writer, ac_end);
    bufferedWriterWrite(writer, idx_name);
    var ac_end2: []const u8 = "++;\n    }\n}\n";
    bufferedWriterWrite(writer, ac_end2);
}

// D7-3: the byte-wise aggregate copy loop. `idx_name` is "_i" or legacy "_j".
fn emitArrayByteCopyLoop(writer: *BufferedWriter, indent_val: u32, dst: []const u8, src: []const u8, form: ArrayCopySourceForm, idx_name: []const u8) void {
    bufferedWriterWriteIndent(writer, indent_val);
    var abc_ob: []const u8 = "{\n    unsigned int ";
    bufferedWriterWrite(writer, abc_ob);
    bufferedWriterWrite(writer, idx_name);
    var abc_ob2: []const u8 = " = 0;\n    while (";
    bufferedWriterWrite(writer, abc_ob2);
    bufferedWriterWrite(writer, idx_name);
    var abc_ob3: []const u8 = " < sizeof(";
    bufferedWriterWrite(writer, abc_ob3);
    bufferedWriterWrite(writer, dst);
    var abc_m1: []const u8 = ")) {\n        ((unsigned char*)&";
    bufferedWriterWrite(writer, abc_m1);
    bufferedWriterWrite(writer, dst);
    var abc_m2: []const u8 = ")[";
    bufferedWriterWrite(writer, abc_m2);
    bufferedWriterWrite(writer, idx_name);
    var abc_m3: []const u8 = "] = ((unsigned char*)";
    bufferedWriterWrite(writer, abc_m3);
    if (form == .stored) { var abc_amp: []const u8 = "&"; bufferedWriterWrite(writer, abc_amp); }
    bufferedWriterWrite(writer, src);
    var abc_end: []const u8 = ")[";
    bufferedWriterWrite(writer, abc_end);
    bufferedWriterWrite(writer, idx_name);
    var abc_end2: []const u8 = "];\n        ";
    bufferedWriterWrite(writer, abc_end2);
    bufferedWriterWrite(writer, idx_name);
    var abc_end3: []const u8 = "++;\n    }\n}\n";
    bufferedWriterWrite(writer, abc_end3);
}

// F2/D17+D25: one array-value copy dispatcher. Scalar-element arrays use the
// existing element loop; any array whose element is itself an array uses the
// existing destination-sized byte loop. Shared by `.assign`, optional array
// wrap/unwrap, and hidden-result return stores.
fn typeIsPlainArray(reg: *TypeRegistry, tid: u32) bool {
    if (tid == @intCast(u32, 0xFFFFFFFF) or tid == type_mod.TYPE_UNDEFINED or tid == type_mod.TYPE_VOID) return false;
    if (@intCast(usize, tid) >= reg.types_len) return false;
    return reg.types_items[@intCast(usize, tid)].kind == type_mod.TypeKind.array_type;
}

fn hiddenResultEligible(emitter: *C89Emitter, return_type: u32, is_extern: u8, is_export: u8) bool {
    if (is_extern != @intCast(u8, 0)) return false;
    if (is_export != @intCast(u8, 0)) return false;
    return typeIsPlainArray(emitter.registry, return_type);
}

fn emitArrayValueCopy(emitter: *C89Emitter, tid: u32, dst: []const u8, src: []const u8, form: ArrayCopySourceForm) void {
    if (!typeIsPlainArray(emitter.registry, tid)) {
        var m: []const u8 = "internal: array-copy destination type is not an array";
        emitArrayCopyIce(emitter, m);
        return;
    }
    if (form == .invalid) {
        var m: []const u8 = "internal: invalid array-copy source form";
        emitArrayCopyIce(emitter, m);
        return;
    }
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    var ap = emitter.registry.array_items[@intCast(usize, ty.payload_idx)];
    var elem_ty = emitter.registry.types_items[@intCast(usize, ap.elem)];
    if (elem_ty.kind == type_mod.TypeKind.array_type) {
        emitArrayByteCopyLoop(&emitter.writer, emitter.indent, dst, src, form, "_i");
    } else {
        emitArrayCopyLoop(&emitter.writer, emitter.indent, dst, src, ap.length, form, "_i");
    }
}

// F10: the forced-byte entry for legacy field/index/global sinks. Validates
// its destination and form before writing any copy statement.
fn emitArrayForcedByteCopy(emitter: *C89Emitter, tid: u32, dst: []const u8, src: []const u8, form: ArrayCopySourceForm, idx_name: []const u8) void {
    if (!typeIsPlainArray(emitter.registry, tid)) {
        var m: []const u8 = "internal: array-copy destination type is not an array";
        emitArrayCopyIce(emitter, m);
        return;
    }
    if (form == .invalid) {
        var m: []const u8 = "internal: invalid array-copy source form";
        emitArrayCopyIce(emitter, m);
        return;
    }
    emitArrayByteCopyLoop(&emitter.writer, emitter.indent, dst, src, form, idx_name);
}

fn optionalPayloadType(reg: *TypeRegistry, opt_tid: u32) u32 {
    if (opt_tid == @intCast(u32, 0xFFFFFFFF) or @intCast(usize, opt_tid) >= reg.types_len) return @intCast(u32, 0);
    var opt_ty = reg.types_items[@intCast(usize, opt_tid)];
    if (opt_ty.kind != TypeKind.optional_type) return @intCast(u32, 0);
    var op = reg.opt_items[@intCast(usize, opt_ty.payload_idx)];
    return op.payload;
}

fn optionalPayloadIsArray(reg: *TypeRegistry, opt_tid: u32) u8 {
    if (typeIsPlainArray(reg, optionalPayloadType(reg, opt_tid))) return @intCast(u8, 1);
    return @intCast(u8, 0);
}

fn tempTypeIsArray(emitter: *C89Emitter, temp_id: u32) u8 {
    var tid = getTempTypeByIndex(emitter, temp_id);
    if (typeIsPlainArray(emitter.registry, tid)) return @intCast(u8, 1);
    return @intCast(u8, 0);
}

fn appendOptionalValueSuffix(buf: []u8, src: []const u8) []const u8 {
    var n: usize = 0;
    while (n < src.len and n + @intCast(usize, 6) < buf.len) : (n += 1) { buf[n] = src[n]; }
    var suf: []const u8 = ".value";
    var si: usize = 0;
    while (si < suf.len and n < buf.len) : (si += 1) { buf[n] = suf[si]; n += 1; }
    return buf[0..n];
}



// D7-3: the `_i` byte-wise aggregate zero loop
//   { unsigned int _i = 0; while (_i < sizeof(NAME)) { ((unsigned char*)&NAME)[_i]
//     = 0; _i++; } }
// (the `.undefined_const` aggregate-element array arm).
fn emitArrayByteZeroLoop(writer: *BufferedWriter, indent_val: u32, name: []const u8) void {
    bufferedWriterWriteIndent(writer, indent_val);
    var abz_ob: []const u8 = "{\n    unsigned int _i = 0;\n    while (_i < sizeof(";
    bufferedWriterWrite(writer, abz_ob);
    bufferedWriterWrite(writer, name);
    var abz_m1: []const u8 = ")) {\n        ((unsigned char*)&";
    bufferedWriterWrite(writer, abz_m1);
    bufferedWriterWrite(writer, name);
    var abz_end: []const u8 = ")[_i] = 0;\n        _i++;\n    }\n}\n";
    bufferedWriterWrite(writer, abz_end);
}

fn emitUndefinedFieldByteZero(writer: *BufferedWriter, result: []const u8, field_name: []const u8) void {
    var ufbz_ob: []const u8 = "{\n    unsigned int _z = 0;\n    while (_z < sizeof(";
    bufferedWriterWrite(writer, ufbz_ob);
    bufferedWriterWrite(writer, result);
    var ufbz_pre: []const u8 = "[_i].";
    bufferedWriterWrite(writer, ufbz_pre);
    bufferedWriterWrite(writer, field_name);
    var ufbz_cond: []const u8 = ")) {\n        ((unsigned char*)&";
    bufferedWriterWrite(writer, ufbz_cond);
    bufferedWriterWrite(writer, result);
    bufferedWriterWrite(writer, ufbz_pre);
    bufferedWriterWrite(writer, field_name);
    var ufbz_end: []const u8 = ")[_z] = 0;\n        _z++;\n    }\n}\n        ";
    bufferedWriterWrite(writer, ufbz_end);
}

fn getBinOpStr(op: u8) []const u8 {
    if (op == @intCast(u8, 0)) { var s: []const u8 = "+"; return s; }
    else if (op == @intCast(u8, 1)) { var s: []const u8 = "-"; return s; }
    else if (op == @intCast(u8, 2)) { var s: []const u8 = "*"; return s; }
    else if (op == @intCast(u8, 3)) { var s: []const u8 = "/"; return s; }
    else if (op == @intCast(u8, 4)) { var s: []const u8 = "%"; return s; }
    else if (op == @intCast(u8, 5)) { var s: []const u8 = "&"; return s; }
    else if (op == @intCast(u8, 6)) { var s: []const u8 = "|"; return s; }
    else if (op == @intCast(u8, 7)) { var s: []const u8 = "^"; return s; }
    else if (op == @intCast(u8, 8)) { var s: []const u8 = "<<"; return s; }
    else if (op == @intCast(u8, 9)) { var s: []const u8 = ">>"; return s; }
    else if (op == @intCast(u8, 10)) { var s: []const u8 = "=="; return s; }
    else if (op == @intCast(u8, 11)) { var s: []const u8 = "!="; return s; }
    else if (op == @intCast(u8, 12)) { var s: []const u8 = "<"; return s; }
    else if (op == @intCast(u8, 13)) { var s: []const u8 = "<="; return s; }
    else if (op == @intCast(u8, 14)) { var s: []const u8 = ">"; return s; }
    else if (op == @intCast(u8, 15)) { var s: []const u8 = ">="; return s; }
    else if (op == @intCast(u8, 16)) { var s: []const u8 = "+"; return s; }
    else if (op == @intCast(u8, 17)) { var s: []const u8 = "-"; return s; }
    else if (op == @intCast(u8, 18)) { var s: []const u8 = "*"; return s; }
    else { var s: []const u8 = "???"; return s; }
}

fn getUnOpStr(op: u8) []const u8 {
    if (op == @intCast(u8, 0)) { var s: []const u8 = "-"; return s; }
    else if (op == @intCast(u8, 1)) { var s: []const u8 = "!"; return s; }
    else if (op == @intCast(u8, 3)) { var s: []const u8 = "-"; return s; }
    else { var s: []const u8 = "~"; return s; }
}

fn writeAllInto(buf: []u8, idx0: usize, s: []const u8) usize {
    if (idx0 > buf.len or s.len > buf.len - idx0) {
        @panic("internal: writeAllInto buffer overflow");
    }
    var idx = idx0;
    var i: usize = @intCast(usize, 0);
    while (i < s.len) : (i += @intCast(usize, 1)) {
        buf[idx] = s[i];
        idx += @intCast(usize, 1);
    }
    return idx;
}

// P6-pre: the const's C carrier is DERIVED at the pre-emit boundary
// (`c89_plan.deriveConstCarrier`, the relocated `intConstTypeForValue` rule)
// and stored as `C89SpellPlan` side-table state keyed by (fn, const-id). This
// is the spell-time READ — the emitter never derives carriers
// (Decision-vs-spelling). The fallback (a plan miss) spells the const's
// semantic type (a LIR fact, not a decision); every post-`lirOptRun` int_const
// has a planned entry (`c89_plan` covers the const-fold and copy-coalescing
// rewrite population), so the fallback is unreachable by construction.
fn planConstCarrierAt(emitter: *C89Emitter, bb_idx: usize, ii: usize, semantic_tid: u32) u32 {
    var ord = c89_plan.spellInstOrd(emitter.current_fn, bb_idx, ii);
    if (c89_plan.spellPlanCarrier(emitter.plan, emitter.plan_fn_key, ord)) |c| {
        return c;
    }
    return semantic_tid;
}

// P11: the usual-arithmetic cast direction is PLANNED at the pre-emit boundary
// (`c89_plan.uacPromoteSide`, the P5 rule re-owned by the C-spelling planner)
// and stored as `C89SpellPlan` side-table state keyed by (fn, inst-ordinal).
// This is the spell-time READ — the emitter never derives the direction
// (Decision-vs-spelling). A plan miss spells no cast (the old `return 2` arm).
fn planUacSideAt(emitter: *C89Emitter, bb_idx: usize, ii: usize) u8 {
    var ord = c89_plan.spellInstOrd(emitter.current_fn, bb_idx, ii);
    if (c89_plan.spellPlanUac(emitter.plan, emitter.plan_fn_key, ord)) |ps| {
        return @intCast(u8, ps);
    }
    return @intCast(u8, 2);
}

fn isAtomicCOperand(s: []const u8) bool {
    if (s.len == @intCast(usize, 0)) return false;
    var i: usize = @intCast(usize, 0);
    while (i < s.len) : (i += @intCast(usize, 1)) {
        var c: u8 = s[i];
        var is_id_ch: bool = (c >= @intCast(u8, 'a') and c <= @intCast(u8, 'z')) or
            (c >= @intCast(u8, 'A') and c <= @intCast(u8, 'Z')) or
            (c >= @intCast(u8, '0') and c <= @intCast(u8, '9')) or
            (c == @intCast(u8, '_'));
        if (!is_id_ch) return false;
    }
    return true;
}

fn getUnsignedCTypeName(reg: *TypeRegistry, mangler: *NameMangler, tid: u32) []const u8 {
    var ty = reg.types_items[@intCast(usize, tid)];
    var k = ty.kind;
    if (k == TypeKind.arb_uint_type or k == TypeKind.arb_int_type) {
        if (ty.size == @intCast(u32, 1)) { var s: []const u8 = "unsigned char"; return s; }
        if (ty.size == @intCast(u32, 2)) { var s: []const u8 = "unsigned short"; return s; }
        if (ty.size == @intCast(u32, 4)) { var s: []const u8 = "unsigned int"; return s; }
        return getCTypeName(reg, mangler, type_mod.TYPE_U64);
    }
    if (k == TypeKind.null_type or k == TypeKind.undefined_type) {
        return getCTypeName(reg, mangler, tid);
    }
    var w = type_mod.typeKindIntWidthBytes(k);
    if (w == @intCast(u32, 1)) { var s: []const u8 = "unsigned char"; return s; }
    if (w == @intCast(u32, 2)) { var s: []const u8 = "unsigned short"; return s; }
    if (w == @intCast(u32, 4)) { var s: []const u8 = "unsigned int"; return s; }
    if (w == @intCast(u32, 8)) { return getCTypeName(reg, mangler, type_mod.TYPE_U64); }
    return getCTypeName(reg, mangler, tid);
}


fn writeSatNegDecimal(v: u64, buf: []u8) []const u8 {
    var ib: [24]u8 = undefined;
    var il = itoa_mod.itoa64(v, ib[0..]);
    var sidx: usize = @intCast(usize, 23) - @intCast(usize, il);
    var idx: usize = @intCast(usize, 0);
    if (v > @intCast(u64, 2147483647)) {
        idx = writeAllInto(buf, idx, "(-Z98_I64_C(");
        idx = writeAllInto(buf, idx, ib[sidx..@intCast(usize, 23)]);
        idx = writeAllInto(buf, idx, "))");
    } else {
        buf[0] = @intCast(u8, '-');
        idx = @intCast(usize, 1);
        idx = writeAllInto(buf, idx, ib[sidx..@intCast(usize, 23)]);
    }
    return buf[0..idx];
}

fn writeSatUnsDecimal(v: u64, buf: []u8) []const u8 {
    var ib: [24]u8 = undefined;
    var il = itoa_mod.itoa64(v, ib[0..]);
    var idx: usize = @intCast(usize, 23) - @intCast(usize, il);
    var pos: usize = @intCast(usize, 0);
    if (v > @intCast(u64, 4294967295)) {
        pos = writeAllInto(buf, pos, "Z98_U64_C(");
        pos = writeAllInto(buf, pos, ib[idx..@intCast(usize, 23)]);
        pos = writeAllInto(buf, pos, ")");
    } else {
        pos = writeAllInto(buf, pos, ib[idx..@intCast(usize, 23)]);
        if (v > @intCast(u64, 2147483647)) {
            pos = writeAllInto(buf, pos, "u");
        }
    }
    return buf[0..pos];
}

fn writeSatSignedMaxDecimal(v: u64, buf: []u8) []const u8 {
    var ib: [24]u8 = undefined;
    var il = itoa_mod.itoa64(v, ib[0..]);
    var idx: usize = @intCast(usize, 23) - @intCast(usize, il);
    var pos: usize = @intCast(usize, 0);
    if (v > @intCast(u64, 2147483647)) {
        pos = writeAllInto(buf, pos, "Z98_I64_C(");
        pos = writeAllInto(buf, pos, ib[idx..@intCast(usize, 23)]);
        pos = writeAllInto(buf, pos, ")");
    } else {
        pos = writeAllInto(buf, pos, ib[idx..@intCast(usize, 23)]);
    }
    return buf[0..pos];
}

fn satMaxLitBound(width_bits: u32, buf: []u8) []const u8 {
    if (width_bits == @intCast(u32, 8)) { var s: []const u8 = "127"; return s; }
    if (width_bits == @intCast(u32, 16)) { var s: []const u8 = "32767"; return s; }
    if (width_bits == @intCast(u32, 32)) { var s: []const u8 = "2147483647"; return s; }
    if (width_bits == @intCast(u32, 64)) { var s: []const u8 = "Z98_I64_MAX"; return s; }
    var sm: u64 = @intCast(u64, 0);
    if (width_bits < @intCast(u32, 64) and width_bits > @intCast(u32, 0)) {
        sm = (@intCast(u64, 1) << @intCast(u64, width_bits - @intCast(u32, 1))) - @intCast(u64, 1);
    }
    return writeSatSignedMaxDecimal(sm, buf);
}

fn satMinLitBound(width_bits: u32, buf: []u8) []const u8 {
    if (width_bits == @intCast(u32, 8)) { var s: []const u8 = "(-128)"; return s; }
    if (width_bits == @intCast(u32, 16)) { var s: []const u8 = "(-32768)"; return s; }
    if (width_bits == @intCast(u32, 32)) { var s: []const u8 = "(-2147483647 - 1)"; return s; }
    if (width_bits == @intCast(u32, 64)) { var s: []const u8 = "Z98_I64_MIN"; return s; }
    var sb: u64 = @intCast(u64, 0);
    if (width_bits < @intCast(u32, 64) and width_bits > @intCast(u32, 0)) {
        sb = @intCast(u64, 1) << @intCast(u64, width_bits - @intCast(u32, 1));
    }
    return writeSatNegDecimal(sb, buf);
}

// A16F: render a signed integer whose magnitude is the type minimum
// (2^(width-1)). `-<magnitude>` is not representable in the signed type, and
// the width-64 magnitude literal (9223372036854775808) is not C89-clean, so
// emit the portable `(<type>)(-<max> - 1)` form (the same form the -fsafe
// bound helpers use). Writes the value and returns true when handled.
fn writeMinSignedIntLiteral(emitter: *C89Emitter, temp_type_id: u32, width_bits: u32, magnitude: u64) bool {
    if (width_bits < @intCast(u32, 1) or width_bits > @intCast(u32, 64)) return false;
    var min_mag = @intCast(u64, 1) << @intCast(u64, width_bits - @intCast(u32, 1));
    if (magnitude != min_mag) return false;
    var cname = getCTypeName(emitter.registry, emitter.mangler, temp_type_id);
    var lp: []const u8 = "(";
    bufferedWriterWrite(&emitter.writer, lp);
    bufferedWriterWrite(&emitter.writer, cname);
    var rp: []const u8 = ")";
    bufferedWriterWrite(&emitter.writer, rp);
    var min_buf: [40]u8 = undefined;
    var min_lit = satMinLitBound(width_bits, min_buf[0..]);
    bufferedWriterWrite(&emitter.writer, min_lit);
    return true;
}

fn satMinMagLitBound(width_bits: u32, buf: []u8) []const u8 {
    if (width_bits == @intCast(u32, 8)) { var s: []const u8 = "128"; return s; }
    if (width_bits == @intCast(u32, 16)) { var s: []const u8 = "32768"; return s; }
    if (width_bits == @intCast(u32, 32)) { var s: []const u8 = "2147483648"; return s; }
    if (width_bits == @intCast(u32, 64)) { var s: []const u8 = "Z98_U64_C(9223372036854775808)"; return s; }
    var sb: u64 = @intCast(u64, 0);
    if (width_bits < @intCast(u32, 64) and width_bits > @intCast(u32, 0)) {
        sb = @intCast(u64, 1) << @intCast(u64, width_bits - @intCast(u32, 1));
    }
    return writeSatUnsDecimal(sb, buf);
}

fn satMaxULitBound(width_bits: u32, buf: []u8) []const u8 {
    if (width_bits == @intCast(u32, 8)) { var s: []const u8 = "255"; return s; }
    if (width_bits == @intCast(u32, 16)) { var s: []const u8 = "65535"; return s; }
    if (width_bits == @intCast(u32, 32)) { var s: []const u8 = "0xFFFFFFFFu"; return s; }
    if (width_bits == @intCast(u32, 64)) { var s: []const u8 = "Z98_U64_MAX"; return s; }
    var um: u64 = @intCast(u64, 0);
    if (width_bits < @intCast(u32, 64)) {
        um = (@intCast(u64, 1) << @intCast(u64, width_bits)) - @intCast(u64, 1);
    } else {
        um = 0xFFFFFFFFFFFFFFFF;
    }
    return writeSatUnsDecimal(um, buf);
}

fn writeWidthMaskString(writer: *BufferedWriter, width_bits: u32) void {
    var mask: u64 = @intCast(u64, 0);
    if (width_bits < @intCast(u32, 64)) {
        mask = (@intCast(u64, 1) << @intCast(u64, width_bits)) - @intCast(u64, 1);
    } else {
        mask = 0xFFFFFFFFFFFFFFFF;
    }
    var ib: [24]u8 = undefined;
    var il = itoa_mod.itoa64(mask, ib[0..]);
    var is_idx = @intCast(u32, @intCast(u32, 23) - il);
    var is_start: usize = @intCast(usize, is_idx);
    var is_end: usize = @intCast(usize, 23);
    if (mask > @intCast(u64, 4294967295)) {
        var wp: []const u8 = "Z98_U64_C("; bufferedWriterWrite(writer, wp);
        bufferedWriterWrite(writer, ib[is_start..is_end]);
        var wc: []const u8 = ")"; bufferedWriterWrite(writer, wc);
    } else {
        bufferedWriterWrite(writer, ib[is_start..is_end]);
        if (mask > @intCast(u64, 2147483647)) {
            var usuf: []const u8 = "u"; bufferedWriterWrite(writer, usuf);
        }
    }
}

fn writeWidthSignBitString(writer: *BufferedWriter, width_bits: u32) void {
    var sb: u64 = @intCast(u64, 0);
    if (width_bits < @intCast(u32, 64) and width_bits > @intCast(u32, 0)) {
        sb = @intCast(u64, 1) << @intCast(u64, width_bits - @intCast(u32, 1));
    }
    var ib: [24]u8 = undefined;
    var il = itoa_mod.itoa64(sb, ib[0..]);
    var is_idx = @intCast(u32, @intCast(u32, 23) - il);
    var is_start: usize = @intCast(usize, is_idx);
    var is_end: usize = @intCast(usize, 23);
    if (sb > @intCast(u64, 4294967295)) {
        var wp: []const u8 = "Z98_U64_C("; bufferedWriterWrite(writer, wp);
        bufferedWriterWrite(writer, ib[is_start..is_end]);
        var wc: []const u8 = ")"; bufferedWriterWrite(writer, wc);
    } else {
        bufferedWriterWrite(writer, ib[is_start..is_end]);
        if (sb > @intCast(u64, 2147483647)) {
            var usuf: []const u8 = "u"; bufferedWriterWrite(writer, usuf);
        }
    }
}




fn isLocalPosUsed(emitter: *C89Emitter, pos: u32) u8 {
    if (pos >= emitter.fl_count) { return @intCast(u8, 1); }
    if (emitter.d4_lread[@intCast(usize, pos)] == @intCast(u8, 0)) { return @intCast(u8, 0); }
    return @intCast(u8, 1);
}

fn isDeadLocalName(emitter: *C89Emitter, name_id: u32) u8 {
    if (name_id == @intCast(u32, 0)) { return @intCast(u8, 0); }
    var li: u32 = @intCast(u32, 0);
    var any_matched: u8 = @intCast(u8, 0);
    while (li < emitter.fl_count) : (li += @intCast(u32, 1)) {
        if (emitter.fl_name_ids[@intCast(usize, li)] == name_id) {
            any_matched = @intCast(u8, 1);
            if (li < @intCast(u32, emitter.current_fn.params.len)) { return @intCast(u8, 0); }
            if (emitter.d4_lread[@intCast(usize, li)] != @intCast(u8, 0)) { return @intCast(u8, 0); }
        }
    }
    if (any_matched != @intCast(u8, 0)) { return @intCast(u8, 1); }
    return @intCast(u8, 0);
}

fn ptrCTypeNameFromElem(reg: *TypeRegistry, mangler: *NameMangler, elem_tid: u32) []const u8 {
    var base_cname = getCTypeName(reg, mangler, elem_tid);
    var pbuf: [128]u8 = undefined;
    var bi: usize = 0;
    while (bi < base_cname.len and bi < @intCast(usize, 126)) : (bi += @intCast(usize, 1)) { pbuf[bi] = base_cname[bi]; }
    pbuf[bi] = '*'; bi += 1;
    pbuf[bi] = 0; bi += 1;
    var ptr_mid = interner_mod.stringInternerIntern(mangler.interner, pbuf[0 .. bi - @intCast(usize, 1)]);
    return interner_mod.stringInternerGet(mangler.interner, ptr_mid);
}

// P6 (Decision-vs-spelling): a pure READ of the recorded temp result type
// (`TempDecl.type_id`). The old re-derivation fallbacks (the written-type
// `d4_wtype` write-scan for UNDEFINED slots) are deleted — the emitter never
// decides a temp's type; the record is authoritative.
// P14 (Class B): the search is the per-fn `t2pos` map read (first-match,
// built once at the fn's emission entry); the filter is unchanged — FAILFAST
// on the FIRST match's `0xFFFFFFFF`/`TYPE_VOID` type (no later-decl
// fall-through), multi-decl first-match which-wins kept.
fn getTempEffType(emitter: *C89Emitter, temp_id: u32, out_type: *u32, out_signed: *u8) u8 {
    if (temp_id >= emitter.t2pos_max) return @intCast(u8, 0);
    var p = emitter.t2pos[@intCast(usize, temp_id)];
    if (p == @intCast(u32, 0xFFFFFFFF)) return @intCast(u8, 0);
    var eff: u32 = emitter.current_fn.hoisted_temps.items[@intCast(usize, p)].type_id;
    if (eff != @intCast(u32, 0xFFFFFFFF) and eff != type_mod.TYPE_VOID) {
        out_type.* = eff;
        var bty = emitter.registry.types_items[@intCast(usize, eff)];
        if (type_mod.typeKindIsSignedIntBase(bty.kind) != @intCast(u8, 0) or bty.kind == TypeKind.undefined_type or bty.kind == TypeKind.null_type) {
            out_signed.* = @intCast(u8, 1);
        } else {
            out_signed.* = @intCast(u8, 0);
        }
        return @intCast(u8, 1);
    }
    return @intCast(u8, 0);
}

// P6 (Amendment 5 ruling 2): saturation semantics are carried on the inst
// (`result_type`/`width`/`is_signed`, recorded at lowering via P5 predicates).
// This helper SPELLS only — the old `typeRegistryIntWidthBits` derivation and
// the emit-time type inspection are gone.
fn emitSatBinary(emitter: *C89Emitter, op: u8, lhs: []const u8, rhs: []const u8, result: []const u8, result_type: u32, width: u8, is_signed: u8) void {
    var width_bits: u32 = @intCast(u32, width);
    var max_buf: [64]u8 = undefined;
    var min_buf: [64]u8 = undefined;
    var minmag_buf: [64]u8 = undefined;
    var maxu_buf: [64]u8 = undefined;
    var max_lit = satMaxLitBound(width_bits, max_buf[0..]);
    var min_lit = satMinLitBound(width_bits, min_buf[0..]);
    var minmag_lit = satMinMagLitBound(width_bits, minmag_buf[0..]);
    var maxu_lit = satMaxULitBound(width_bits, maxu_buf[0..]);
    var width_lit: [12]u8 = undefined;
    var wl = itoa_mod.itoa(@intCast(u32, width_bits), width_lit[0..]);
    var wls: usize = @intCast(usize, 11) - @intCast(usize, wl);
    var width_s = width_lit[wls..@intCast(usize, 11)];
    var sp: []const u8 = " ";
    var eqs: []const u8 = " = ";
    var lp: []const u8 = "(";
    var rp: []const u8 = ")";
    var gt0: []const u8 = " > 0 && ";
    var lt0: []const u8 = " < 0 && ";
    var gtp: []const u8 = " > (";
    var ltp: []const u8 = " < (";
    var sub: []const u8 = " - ";
    var add: []const u8 = " + ";
    var mul: []const u8 = " * ";
    var div: []const u8 = " / ";
    var shl: []const u8 = " << ";
    var shr: []const u8 = " >> ";
    var ge: []const u8 = " >= ";
    var gt: []const u8 = " > ";
    var ctq: []const u8 = ")) ? ";
    var ot2: []const u8 = " : ((";
    var ot1: []const u8 = " : (";
    var colon: []const u8 = " : ";
    var eq0ll: []const u8 = " == 0) ? 0 : ((((z64)";
    var gtp_ll: []const u8 = ") > ";
    var qm: []const u8 = ") ? ";
    var ltp_ll: []const u8 = ") < ";
    var cl4: []const u8 = ")));";
    var qo2: []const u8 = ") ? ((";
    var lt0q: []const u8 = " < 0) ? ";
    var co3: []const u8 = ") : ((";
    var ge0o2: []const u8 = " >= 0) ? ((";
    var o2c: []const u8 = ")((";
    var o1c: []const u8 = ")(";
    var div0ull: []const u8 = " / (Z98_U64_C(0) - (zu64)";
    var negll: []const u8 = "(zu64)(-(z64)";
    var nz_and: []const u8 = " != 0 && ";
    var q0c: []const u8 = ") ? 0 : (";
    var nz_q: []const u8 = " != 0) ? ";
    var z0o2: []const u8 = " : 0) : ((";
    var zero_ull: []const u8 = "Z98_U64_C(0) - (zu64)";
    var qoo: []const u8 = " ? ((";
    var o3: []const u8 = " : ((";
    var gt0q: []const u8 = " > 0) ? ";
    var z0c2: []const u8 = " : 0))";
    var oo2: []const u8 = "((";
    var cgtp2: []const u8 = ") > (";
    var ge0: []const u8 = " >= 0 && ";
    var cl1: []const u8 = ");";
    var sm: []const u8 = ";";
    var cl2: []const u8 = "));";
    var eq0q: []const u8 = " == 0) ? 0 : (";
    var gt0q2: []const u8 = " > 0) ? (";
    var ullb: []const u8 = "(zu64)";
    var clx2: []const u8 = "))";
    var clx3: []const u8 = ")))";
    var clx5: []const u8 = ")))))";
    var nl: []const u8 = "\n";
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, result);
    bufferedWriterWrite(&emitter.writer, eqs);
    if (is_signed != @intCast(u8, 0)) {
        var stype = getCTypeName(emitter.registry, emitter.mangler, result_type);
        var utype = getUnsignedCTypeName(emitter.registry, emitter.mangler, result_type);
        if (op == @intCast(u8, 19)) {
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, gt0);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, gtp);
            bufferedWriterWrite(&emitter.writer, max_lit);
            bufferedWriterWrite(&emitter.writer, sub);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, ctq);
            bufferedWriterWrite(&emitter.writer, max_lit);
            bufferedWriterWrite(&emitter.writer, ot2);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, lt0);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, ltp);
            bufferedWriterWrite(&emitter.writer, min_lit);
            bufferedWriterWrite(&emitter.writer, sub);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, ctq);
            bufferedWriterWrite(&emitter.writer, min_lit);
            bufferedWriterWrite(&emitter.writer, ot1);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, add);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, cl2);
        } else if (op == @intCast(u8, 20)) {
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, ge0);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, ltp);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, sub);
            bufferedWriterWrite(&emitter.writer, max_lit);
            bufferedWriterWrite(&emitter.writer, ctq);
            bufferedWriterWrite(&emitter.writer, max_lit);
            bufferedWriterWrite(&emitter.writer, ot2);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, lt0);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, gtp);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, sub);
            bufferedWriterWrite(&emitter.writer, min_lit);
            bufferedWriterWrite(&emitter.writer, ctq);
            bufferedWriterWrite(&emitter.writer, min_lit);
            bufferedWriterWrite(&emitter.writer, ot1);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, sub);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, cl2);
        } else if (op == @intCast(u8, 21)) {
            if (width_bits == @intCast(u32, 64)) {
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, eq0q);
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, gt0q2);
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, gtp);
                bufferedWriterWrite(&emitter.writer, max_lit);
                bufferedWriterWrite(&emitter.writer, div);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, ctq);
                bufferedWriterWrite(&emitter.writer, max_lit);
                bufferedWriterWrite(&emitter.writer, ot2);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, ltp);
                bufferedWriterWrite(&emitter.writer, min_lit);
                bufferedWriterWrite(&emitter.writer, div);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, ctq);
                bufferedWriterWrite(&emitter.writer, min_lit);
                bufferedWriterWrite(&emitter.writer, ot1);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, mul);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, clx3);
                bufferedWriterWrite(&emitter.writer, colon);
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, lt0q);
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, ltp);
                bufferedWriterWrite(&emitter.writer, max_lit);
                bufferedWriterWrite(&emitter.writer, div);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, ctq);
                bufferedWriterWrite(&emitter.writer, max_lit);
                bufferedWriterWrite(&emitter.writer, ot1);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, mul);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, rp);
                bufferedWriterWrite(&emitter.writer, co3);
                bufferedWriterWrite(&emitter.writer, ullb);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, gtp);
                bufferedWriterWrite(&emitter.writer, minmag_lit);
                bufferedWriterWrite(&emitter.writer, div0ull);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, clx2);
                bufferedWriterWrite(&emitter.writer, qm);
                bufferedWriterWrite(&emitter.writer, min_lit);
                bufferedWriterWrite(&emitter.writer, ot1);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, mul);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, clx5);
                bufferedWriterWrite(&emitter.writer, sm);
            } else {
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, eq0ll);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, mul);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, gtp_ll);
                bufferedWriterWrite(&emitter.writer, max_lit);
                bufferedWriterWrite(&emitter.writer, qm);
                bufferedWriterWrite(&emitter.writer, max_lit);
                bufferedWriterWrite(&emitter.writer, colon);
                bufferedWriterWrite(&emitter.writer, lp);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, eq0ll);
                bufferedWriterWrite(&emitter.writer, lhs);

                bufferedWriterWrite(&emitter.writer, mul);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, ltp_ll);
                bufferedWriterWrite(&emitter.writer, min_lit);
                bufferedWriterWrite(&emitter.writer, qm);
                bufferedWriterWrite(&emitter.writer, min_lit);
                bufferedWriterWrite(&emitter.writer, ot1);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, mul);
                bufferedWriterWrite(&emitter.writer, rhs);
                bufferedWriterWrite(&emitter.writer, cl4);
            }
        } else {
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, ge);
            bufferedWriterWrite(&emitter.writer, width_s);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, qoo);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, lt0q);
            bufferedWriterWrite(&emitter.writer, min_lit);
            bufferedWriterWrite(&emitter.writer, colon);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, gt0q);
            bufferedWriterWrite(&emitter.writer, max_lit);
            bufferedWriterWrite(&emitter.writer, z0c2);
            bufferedWriterWrite(&emitter.writer, o3);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, lt0q);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, oo2);
            if (width_bits == @intCast(u32, 64)) {
                bufferedWriterWrite(&emitter.writer, zero_ull);
                bufferedWriterWrite(&emitter.writer, lhs);
            } else {
                bufferedWriterWrite(&emitter.writer, negll);
                bufferedWriterWrite(&emitter.writer, lhs);
                bufferedWriterWrite(&emitter.writer, rp);
            }
            bufferedWriterWrite(&emitter.writer, cgtp2);
            bufferedWriterWrite(&emitter.writer, minmag_lit);
            bufferedWriterWrite(&emitter.writer, shr);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, ctq);
            bufferedWriterWrite(&emitter.writer, min_lit);
            bufferedWriterWrite(&emitter.writer, colon);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, stype);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, utype);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, shl);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, colon);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, oo2);
            bufferedWriterWrite(&emitter.writer, utype);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, gtp);
            bufferedWriterWrite(&emitter.writer, max_lit);
            bufferedWriterWrite(&emitter.writer, shr);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, ctq);
            bufferedWriterWrite(&emitter.writer, max_lit);
            bufferedWriterWrite(&emitter.writer, colon);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, stype);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, utype);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, shl);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, rp);
            bufferedWriterWrite(&emitter.writer, sm);
        }
    } else {
        if (op == @intCast(u8, 19)) {
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, gtp);
            bufferedWriterWrite(&emitter.writer, maxu_lit);
            bufferedWriterWrite(&emitter.writer, sub);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, ctq);
            bufferedWriterWrite(&emitter.writer, maxu_lit);
            bufferedWriterWrite(&emitter.writer, ot1);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, add);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, cl1);
        } else if (op == @intCast(u8, 20)) {
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, gt);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, q0c);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, sub);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, cl1);
        } else if (op == @intCast(u8, 21)) {
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, nz_and);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, gtp);
            bufferedWriterWrite(&emitter.writer, maxu_lit);
            bufferedWriterWrite(&emitter.writer, div);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, ctq);
            bufferedWriterWrite(&emitter.writer, maxu_lit);
            bufferedWriterWrite(&emitter.writer, ot1);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, mul);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, cl1);
        } else {
            bufferedWriterWrite(&emitter.writer, lp);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, ge);
            bufferedWriterWrite(&emitter.writer, width_s);
            bufferedWriterWrite(&emitter.writer, qo2);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, nz_q);
            bufferedWriterWrite(&emitter.writer, maxu_lit);
            bufferedWriterWrite(&emitter.writer, z0o2);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, gtp);
            bufferedWriterWrite(&emitter.writer, maxu_lit);
            bufferedWriterWrite(&emitter.writer, shr);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, ctq);
            bufferedWriterWrite(&emitter.writer, maxu_lit);
            bufferedWriterWrite(&emitter.writer, ot1);
            bufferedWriterWrite(&emitter.writer, lhs);
            bufferedWriterWrite(&emitter.writer, shl);
            bufferedWriterWrite(&emitter.writer, rhs);
            bufferedWriterWrite(&emitter.writer, cl2);
        }
    }
    bufferedWriterWrite(&emitter.writer, nl);
}





// Task 1 (z98-print-formatting): the formatting bodies now live in the Z98
// std module `sf/src/std_fmt.zig` (`std.fmt`). This returns the std.fmt SOURCE
// name for the (type × specifier) route; getPrintFnName then mangles it
// against the auto-imported std_fmt module, so every `.print_val` call site is
// a normal cross-module Z98 call and the C `std_print_*` ABI names are retired.
//
// Task 2: integer-like kinds (fixed ints, arbitrary-width ints, c_char, enum,
// integer_literal) route by width/signedness via typeRegistryIntWidthBits /
// typeRegistryIntIsSigned (frozen table task-0-report.md rows A7-A17). usize is
// 32-bit unsigned in Z98; a 33..64-bit type takes the U64/I64 routes. An
// untyped integer_literal argument is materialised by lowering as a
// fact-carryed const (P6-pre fix: the C carrier is planned at the boundary
// and read from `C89SpellPlan`; the print route reads the same planned
// carrier for fact-carryed materializations), so this arm's
// 32-bit signed fallback only sees a non-folded untyped temp whose exact value
// already fits i32 (e.g. some builtin results). f32/f64, bool, u8{c} and
// slices keep their explicit arms; any other kind keeps the defensive printI32
// fallback (Task 3 adds the validator that rejects those arguments).
fn printKindIsIntegerLike(k: TypeKind) bool {
    if (type_mod.typeKindIsSignedIntBase(k) != @intCast(u8, 0)) return true;
    if (type_mod.typeKindIsUnsignedIntBase(k) != @intCast(u8, 0)) return true;
    if (k == TypeKind.c_char_type or k == TypeKind.enum_type or k == TypeKind.integer_literal_type) return true;
    return false;
}

fn printFnSourceName(reg: *TypeRegistry, tid: u32, fmt: u8) []const u8 {
    var ty = reg.types_items[@intCast(usize, tid)];
    if (ty.kind == TypeKind.f64_type or ty.kind == TypeKind.f32_type) { var s: []const u8 = "printF64"; return s; }
    if (ty.kind == TypeKind.bool_type) { var s: []const u8 = "printBool"; return s; }
    if (ty.kind == TypeKind.u8_type and fmt == @intCast(u8, 'c')) { var s: []const u8 = "printChar"; return s; }
    if (ty.kind == TypeKind.slice_type) { var s: []const u8 = "printStr"; return s; }
    if (printKindIsIntegerLike(ty.kind)) {
        var width_bits: u8 = type_mod.typeRegistryIntWidthBits(reg, tid);
        var is_signed: bool = type_mod.typeRegistryIntIsSigned(reg, tid);
        if (ty.kind == TypeKind.integer_literal_type) {
            width_bits = @intCast(u8, 32);
            is_signed = true;
        }
        var is_hex: u8 = if (fmt == @intCast(u8, 'x')) @intCast(u8, 1) else @intCast(u8, 0);
        if (width_bits > @intCast(u8, 32)) {
            if (is_hex != @intCast(u8, 0)) {
                if (is_signed) { var h64s: []const u8 = "printHexI64"; return h64s; }
                { var h64u: []const u8 = "printHexU64"; return h64u; }
            }
            if (is_signed) { var d64s: []const u8 = "printI64"; return d64s; }
            { var d64u: []const u8 = "printU64"; return d64u; }
        }
        if (is_hex != @intCast(u8, 0)) {
            if (is_signed) { var h32s: []const u8 = "printHexI32"; return h32s; }
            { var h32u: []const u8 = "printHexU32"; return h32u; }
        }
        if (is_signed) { var d32s: []const u8 = "printI32"; return d32s; }
        { var d32u: []const u8 = "printU32"; return d32u; }
    }
    { var fallback: []const u8 = "printI32"; return fallback; }
}

// Mangle an arbitrary std.fmt source name against the auto-imported std_fmt
// module. Task 5 uses this for the existing `printStr` primitive, so the new
// enum/error-set lookup printers need no new std_fmt function (adding one would
// move the four pinned 4-MD5 gate dumps — their module C is dumped in full).
fn stdFmtSourceSymbol(emitter: *C89Emitter, src: []const u8) []const u8 {
    if (emitter.std_fmt_module_id == @intCast(u32, 0xFFFFFFFF)) return src;
    var src_id = interner_mod.stringInternerIntern(emitter.interner, src);
    var mangled_id = nm_mod.nameManglerMangle(emitter.mangler, src_id, @intCast(u8, 0), emitter.std_fmt_module_id);
    return interner_mod.stringInternerGet(emitter.interner, mangled_id);
}

fn getPrintFnName(emitter: *C89Emitter, tid: u32, fmt: u8) []const u8 {
    return stdFmtSourceSymbol(emitter, printFnSourceName(emitter.registry, tid, fmt));
}

// ============================================================================
// Task 4 (z98-print-formatting): compiler-generated aggregate/tuple printers.
//
// A `print("{}", .{agg})` lowers to a `.print_val` whose type is a struct /
// union / tagged union / packed union / tuple; there are no Z98 generics, so
// the emitter generates a per-type static C printer that walks the fields and
// calls the `std.fmt` field printers. Output matches upstream Zig's
// `Io.Writer.printValue` aggregate arms exactly, including its recursion cap
// (`std.fmt.default_max_depth = 3`): a nested aggregate at depth 0 prints
// `.{ ... }`, and an untagged auto union always prints `.{ ... }` (Zig never
// reads an untagged union field).
//
// Printers are emitted in dependency (post-order) order, so no forward
// declarations are needed; they are `static`, so two modules printing the same
// type do not collide at link time.
// ============================================================================

const kPrintAggMaxDepth: u32 = 3; // std.fmt.default_max_depth (upstream Zig)
const kAggAccessCap: usize = 256;

fn printAggKind(k: TypeKind) bool {
    if (k == TypeKind.struct_type) return true;
    if (k == TypeKind.union_type) return true;
    if (k == TypeKind.tagged_union_type) return true;
    if (k == TypeKind.tuple_type) return true;
    if (k == TypeKind.packed_union_type) return true;
    return false;
}

// Task 5: kinds whose `{}` route is the compiler-generated name-table printer
// (`.member` / `error.Name`).
fn printNameRouteKind(k: TypeKind) bool {
    if (k == TypeKind.enum_type) return true;
    if (k == TypeKind.error_set_type) return true;
    return false;
}

// D7-8: the shared `{}`/field print-route classification, in the exact probe
// order both `emitAggValue` and `.print_val` used (pointer before aggregate
// before name before scalar). Callers keep their own argument/depth/indent
// rendering.
const kPrintRoutePtr: u8 = @intCast(u8, 0);
const kPrintRouteAgg: u8 = @intCast(u8, 1);
const kPrintRouteName: u8 = @intCast(u8, 2);
const kPrintRouteScalar: u8 = @intCast(u8, 3);

fn printValueRoute(k: TypeKind) u8 {
    if (k == TypeKind.ptr_type or k == TypeKind.many_ptr_type) return kPrintRoutePtr;
    if (printAggKind(k)) return kPrintRouteAgg;
    if (printNameRouteKind(k)) return kPrintRouteName;
    return kPrintRouteScalar;
}

// z98_printEnum_<tid> / z98_printErrorSet_<tid>.
fn namePrinterName(emitter: *C89Emitter, tid: u32) []const u8 {
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    var prefix: []const u8 = "z98_printEnum_";
    if (ty.kind == TypeKind.error_set_type) { var p2: []const u8 = "z98_printErrorSet_"; prefix = p2; }
    return nm_mod.nameManglerMintIndexName(emitter.mangler, prefix, tid);
}

// z98_printStruct_<tid> / printUnion_ / printTaggedUnion_ / printPackedUnion_ /
// printTuple_. The `z98_` prefix avoids any collision with source symbols
// (extern functions keep their source name).
fn aggPrinterName(emitter: *C89Emitter, tid: u32) []const u8 {
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    var prefix: []const u8 = "z98_printStruct_";
    if (ty.kind == TypeKind.union_type) { var p2: []const u8 = "z98_printUnion_"; prefix = p2; }
    else if (ty.kind == TypeKind.tagged_union_type) { var p3: []const u8 = "z98_printTaggedUnion_"; prefix = p3; }
    else if (ty.kind == TypeKind.packed_union_type) { var p4: []const u8 = "z98_printPackedUnion_"; prefix = p4; }
    else if (ty.kind == TypeKind.tuple_type) { var p5: []const u8 = "z98_printTuple_"; prefix = p5; }
    return nm_mod.nameManglerMintIndexName(emitter.mangler, prefix, tid);
}

fn aggAccessAppend(buf: *[kAggAccessCap]u8, pos: usize, s: []const u8) usize {
    var p = pos;
    var i: usize = @intCast(usize, 0);
    while (i < s.len and p < kAggAccessCap) : (i += @intCast(usize, 1)) { buf[p] = s[i]; p += @intCast(usize, 1); }
    return p;
}

fn aggAccessAppendIndex(buf: *[kAggAccessCap]u8, pos: usize, idx: u32) usize {
    var p = pos;
    var db: [16]u8 = undefined;
    var dl = itoa_mod.itoa(idx, db[0..]);
    var ds: usize = @intCast(usize, 15) - @intCast(usize, dl);
    var i: usize = ds;
    while (i < @intCast(usize, 15) and p < kAggAccessCap) : (i += @intCast(usize, 1)) { buf[p] = db[i]; p += @intCast(usize, 1); }
    return p;
}

// Print one field/element value: a nested aggregate recurses through its
// generated printer with depth-1; an enum/error-set recurses through its
// generated name printer (Task 5); every other kind uses the same `{}` route as
// a top-level argument (the validator admits only kinds with a final route).
fn emitAggValue(emitter: *C89Emitter, tid: u32, access: []const u8) void {
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    var route = printValueRoute(ty.kind);
    if (route == kPrintRoutePtr) {
        // Task 6: pointer / fn-pointer field -> the Zig `{any}` pointer route
        // (one-pointer: address or pointee delegation; many-pointer: address
        // only), nested at depth d - 1.
        emitPtrValuePrint(emitter, tid, @intCast(u8, 0), @intCast(u32, 0), access, @intCast(u8, 0));
    } else if (route == kPrintRouteAgg) {
        var pname = aggPrinterName(emitter, tid);
        bufferedWriterWrite(&emitter.writer, pname);
        var o1: []const u8 = "("; bufferedWriterWrite(&emitter.writer, o1);
        bufferedWriterWrite(&emitter.writer, access);
        var o2: []const u8 = ", d - 1);\n"; bufferedWriterWrite(&emitter.writer, o2);
    } else if (route == kPrintRouteName) {
        var pname = namePrinterName(emitter, tid);
        bufferedWriterWrite(&emitter.writer, pname);
        var o1: []const u8 = "("; bufferedWriterWrite(&emitter.writer, o1);
        bufferedWriterWrite(&emitter.writer, access);
        var o2: []const u8 = ");\n"; bufferedWriterWrite(&emitter.writer, o2);
    } else {
        var fn_name = getPrintFnName(emitter, tid, @intCast(u8, 'd'));
        bufferedWriterWrite(&emitter.writer, fn_name);
        var o1: []const u8 = "("; bufferedWriterWrite(&emitter.writer, o1);
        bufferedWriterWrite(&emitter.writer, access);
        var o2: []const u8 = ");\n"; bufferedWriterWrite(&emitter.writer, o2);
    }
}

fn aggIndentStmt(emitter: *C89Emitter, s: []const u8) void {
    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
    bufferedWriterWrite(&emitter.writer, s);
}

// ============================================================================
// Task 5 (z98-print-formatting): compiler-generated enum / error-set name
// printers. `{}` on an enum prints upstream Zig's `.member` and `{}` on an error
// set prints `error.Name`, resolved at runtime against compiler-emitted static
// name tables and written with the EXISTING std.fmt `printStr` primitive.
// `std_fmt.zig` is intentionally untouched: the dump carries the reachable
// std_fmt module C in full, so adding a function there would move the four
// pinned 4-MD5 gate dumps.
//
// Table shape (per type, static, emitted immediately before its printer):
//   static const unsigned char z98_etab_<tid>[] = "redgreen";     // name bytes
//   static const unsigned int  z98_eoff_<tid>[] = { 0, 3 };       // byte offsets
//   static const unsigned int  z98_elen_<tid>[] = { 3, 5 };       // byte lengths
//   static const unsigned long long z98_eval_<tid>[] = { 0, 1 };  // member values
// Error sets additionally carry z98_escode_<tid>[] (the global error codes;
// codes start at 1). The printer linearly scans the value/code array (enums are
// small) and prints `.` / `error.` + the matching table entry.
//
// Fallbacks: an enum value with no matching member prints Zig's non-exhaustive
// form `@enumFromInt(<decimal>)` (Zig's exhaustive-invalid behavior is UB; a
// Z98 exhaustive enum can still hold an out-of-range value via `@intToEnum`);
// an error code with no matching tag prints the defined `error.UnknownError`
// (Zig panics on an unknown code in safe modes, so it is unreachable in valid
// programs).
// ============================================================================

fn emitU64Dec(emitter: *C89Emitter, v: u64) void {
    var b: [24]u8 = undefined;
    var l = itoa_mod.itoa64(v, b[0..]);
    var s: usize = @intCast(usize, 23) - @intCast(usize, l);
    bufferedWriterWrite(&emitter.writer, b[s..@intCast(usize, 23)]);
}

fn emitI64Dec(emitter: *C89Emitter, v: i64) void {
    if (v < 0) {
        var minus: []const u8 = "-"; bufferedWriterWrite(&emitter.writer, minus);
        var mag_u: u64 = @bitCast(u64, v);
        mag_u = (~mag_u) +% @intCast(u64, 1);
        emitU64Dec(emitter, mag_u);
    } else {
        emitU64Dec(emitter, @bitCast(u64, v));
    }
}

// Static name blob: the concatenated member/tag name bytes (no separators; the
// offset/length arrays slice it). Member names are identifiers, so only the two
// C-literal escape cases are handled defensively.
fn emitNameBlob(emitter: *C89Emitter, name: []const u8, kind: TypeKind, count: usize, start: usize) void {
    var reg = emitter.registry;
    var t0: []const u8 = "static const unsigned char "; bufferedWriterWrite(&emitter.writer, t0);
    bufferedWriterWrite(&emitter.writer, name);
    var t1: []const u8 = "[] = "; bufferedWriterWrite(&emitter.writer, t1);
    var lit = cStrLiteralOpen(&emitter.writer, kStrEscBlob);
    var mi: usize = @intCast(usize, 0);
    while (mi < count) : (mi += 1) {
        var nid: u32 = @intCast(u32, 0);
        if (kind == TypeKind.enum_type) {
            nid = reg.em_items[start + mi].name_id;
        } else {
            nid = reg.xn_items[start + mi];
        }
        var mname = interner_mod.stringInternerGet(emitter.interner, nid);
        cStrLiteralWriteString(&lit, mname);
    }
    cStrLiteralClose(&lit);
    var t2: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, t2);
}

// Static byte offset / length arrays for the name blob (same iteration order).
fn emitNameOffLen(emitter: *C89Emitter, off_name: []const u8, len_name: []const u8, kind: TypeKind, count: usize, start: usize) void {
    var reg = emitter.registry;
    var o0: []const u8 = "static const unsigned int "; bufferedWriterWrite(&emitter.writer, o0);
    bufferedWriterWrite(&emitter.writer, off_name);
    var o1: []const u8 = "[] = { "; bufferedWriterWrite(&emitter.writer, o1);
    var off: u64 = @intCast(u64, 0);
    var mi: usize = @intCast(usize, 0);
    if (count == @intCast(usize, 0)) { emitU64Dec(emitter, 0); }
    while (mi < count) : (mi += 1) {
        if (mi > @intCast(usize, 0)) { var cm: []const u8 = ", "; bufferedWriterWrite(&emitter.writer, cm); }
        emitU64Dec(emitter, off);
        var nid: u32 = @intCast(u32, 0);
        if (kind == TypeKind.enum_type) { nid = reg.em_items[start + mi].name_id; } else { nid = reg.xn_items[start + mi]; }
        var mname = interner_mod.stringInternerGet(emitter.interner, nid);
        off += @intCast(u64, mname.len);
    }
    var o2: []const u8 = " };\n"; bufferedWriterWrite(&emitter.writer, o2);

    var l0: []const u8 = "static const unsigned int "; bufferedWriterWrite(&emitter.writer, l0);
    bufferedWriterWrite(&emitter.writer, len_name);
    var l1: []const u8 = "[] = { "; bufferedWriterWrite(&emitter.writer, l1);
    mi = @intCast(usize, 0);
    if (count == @intCast(usize, 0)) { emitU64Dec(emitter, 0); }
    while (mi < count) : (mi += 1) {
        if (mi > @intCast(usize, 0)) { var cm2: []const u8 = ", "; bufferedWriterWrite(&emitter.writer, cm2); }
        var nid2: u32 = @intCast(u32, 0);
        if (kind == TypeKind.enum_type) { nid2 = reg.em_items[start + mi].name_id; } else { nid2 = reg.xn_items[start + mi]; }
        var mname2 = interner_mod.stringInternerGet(emitter.interner, nid2);
        emitU64Dec(emitter, @intCast(u64, mname2.len));
    }
    var l2: []const u8 = " };\n"; bufferedWriterWrite(&emitter.writer, l2);
}

fn emitNamePrinterDef(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var cname = getCTypeName(reg, emitter.mangler, tid);
    var pname = namePrinterName(emitter, tid);
    var print_str = stdFmtSourceSymbol(emitter, "printStr");
    var count: usize = @intCast(usize, 0);
    var start: usize = @intCast(usize, 0);
    if (ty.kind == TypeKind.enum_type) {
        if (@intCast(usize, ty.payload_idx) >= reg.en_len) return;
        var ep = reg.en_items[@intCast(usize, ty.payload_idx)];
        count = @intCast(usize, ep.members_count);
        start = @intCast(usize, ep.members_start);
        if (start + count > reg.em_len) return;
    } else {
        if (@intCast(usize, ty.payload_idx) >= reg.es_len) return;
        var esp = reg.es_items[@intCast(usize, ty.payload_idx)];
        count = @intCast(usize, esp.tags_count);
        start = @intCast(usize, esp.tags_start);
        if (start + count > reg.xn_len) return;
    }
    var tab_n: []const u8 = "";
    var off_n: []const u8 = "";
    var len_n: []const u8 = "";
    if (ty.kind == TypeKind.enum_type) {
        tab_n = nm_mod.nameManglerMintIndexName(emitter.mangler, "z98_etab_", tid);
        off_n = nm_mod.nameManglerMintIndexName(emitter.mangler, "z98_eoff_", tid);
        len_n = nm_mod.nameManglerMintIndexName(emitter.mangler, "z98_elen_", tid);
    } else {
        tab_n = nm_mod.nameManglerMintIndexName(emitter.mangler, "z98_estab_", tid);
        off_n = nm_mod.nameManglerMintIndexName(emitter.mangler, "z98_esoff_", tid);
        len_n = nm_mod.nameManglerMintIndexName(emitter.mangler, "z98_eslen_", tid);
    }

    emitNameBlob(emitter, tab_n, ty.kind, count, start);
    emitNameOffLen(emitter, off_n, len_n, ty.kind, count, start);

    var val_n: []const u8 = "";
    if (ty.kind == TypeKind.enum_type) {
        val_n = nm_mod.nameManglerMintIndexName(emitter.mangler, "z98_eval_", tid);
        var v0: []const u8 = "static const zu64 "; bufferedWriterWrite(&emitter.writer, v0);
        bufferedWriterWrite(&emitter.writer, val_n);
        var v1: []const u8 = "[] = { "; bufferedWriterWrite(&emitter.writer, v1);
        if (count == @intCast(usize, 0)) { emitU64Dec(emitter, 0); }
        var mi: usize = @intCast(usize, 0);
        while (mi < count) : (mi += 1) {
            if (mi > @intCast(usize, 0)) { var cm: []const u8 = ", "; bufferedWriterWrite(&emitter.writer, cm); }
            var uls: []const u8 = "Z98_U64_C("; bufferedWriterWrite(&emitter.writer, uls);
            emitU64Dec(emitter, reg.em_items[start + mi].value);
            var ulc: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, ulc);
        }
        var v2: []const u8 = " };\n"; bufferedWriterWrite(&emitter.writer, v2);
    } else {
        val_n = nm_mod.nameManglerMintIndexName(emitter.mangler, "z98_escode_", tid);
        var c0: []const u8 = "static const int "; bufferedWriterWrite(&emitter.writer, c0);
        bufferedWriterWrite(&emitter.writer, val_n);
        var c1: []const u8 = "[] = { "; bufferedWriterWrite(&emitter.writer, c1);
        if (count == @intCast(usize, 0)) { emitU64Dec(emitter, 0); }
        var ci: usize = @intCast(usize, 0);
        while (ci < count) : (ci += @intCast(usize, 1)) {
            if (ci > @intCast(usize, 0)) { var cm2: []const u8 = ", "; bufferedWriterWrite(&emitter.writer, cm2); }
            var code = hash_mod.u32ToU32MapGetOrAddDense(emitter.error_code_registry, reg.xn_items[start + ci]);
            emitU64Dec(emitter, @intCast(u64, code));
        }
        var c2: []const u8 = " };\n"; bufferedWriterWrite(&emitter.writer, c2);
    }

    var h0: []const u8 = "static void "; bufferedWriterWrite(&emitter.writer, h0);
    bufferedWriterWrite(&emitter.writer, pname);
    var h1: []const u8 = "("; bufferedWriterWrite(&emitter.writer, h1);
    bufferedWriterWrite(&emitter.writer, cname);
    var h2: []const u8 = " v) {\n"; bufferedWriterWrite(&emitter.writer, h2);
    var saved_indent: u32 = emitter.indent;
    emitter.indent = @intCast(u32, 1);
    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
    if (ty.kind == TypeKind.enum_type) {
        var i0: []const u8 = "zu64 x = (zu64)v;\n"; bufferedWriterWrite(&emitter.writer, i0);
    } else {
        var i0: []const u8 = "int x = (int)v;\n"; bufferedWriterWrite(&emitter.writer, i0);
    }
    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
    var i1: []const u8 = "unsigned int i = 0;\n"; bufferedWriterWrite(&emitter.writer, i1);
    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
    var w0: []const u8 = "while (i < "; bufferedWriterWrite(&emitter.writer, w0);
    emitU64Dec(emitter, @intCast(u64, count));
    var w1: []const u8 = " && "; bufferedWriterWrite(&emitter.writer, w1);
    bufferedWriterWrite(&emitter.writer, val_n);
    var w2: []const u8 = "[i] != x) { i = i + 1; }\n"; bufferedWriterWrite(&emitter.writer, w2);
    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
    var f0: []const u8 = "if (i < "; bufferedWriterWrite(&emitter.writer, f0);
    emitU64Dec(emitter, @intCast(u64, count));
    var f1: []const u8 = ") {\n"; bufferedWriterWrite(&emitter.writer, f1);
    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 2));
    if (ty.kind == TypeKind.enum_type) {
        var p0: []const u8 = "std_print(\".\");\n"; bufferedWriterWrite(&emitter.writer, p0);
    } else {
        var p0: []const u8 = "std_print(\"error.\");\n"; bufferedWriterWrite(&emitter.writer, p0);
    }
    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 2));
    bufferedWriterWrite(&emitter.writer, print_str);
    var p1: []const u8 = "(&"; bufferedWriterWrite(&emitter.writer, p1);
    bufferedWriterWrite(&emitter.writer, tab_n);
    var p2: []const u8 = "["; bufferedWriterWrite(&emitter.writer, p2);
    bufferedWriterWrite(&emitter.writer, off_n);
    var p3: []const u8 = "[i]], "; bufferedWriterWrite(&emitter.writer, p3);
    bufferedWriterWrite(&emitter.writer, len_n);
    var p4: []const u8 = "[i]);\n"; bufferedWriterWrite(&emitter.writer, p4);
    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 2));
    var p5: []const u8 = "return;\n"; bufferedWriterWrite(&emitter.writer, p5);
    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
    var f2: []const u8 = "}\n"; bufferedWriterWrite(&emitter.writer, f2);
    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
    if (ty.kind == TypeKind.enum_type) {
        var e0: []const u8 = "std_print(\"@enumFromInt(\");\n"; bufferedWriterWrite(&emitter.writer, e0);
        bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
        var dec_name = getPrintFnName(emitter, tid, @intCast(u8, 'd'));
        bufferedWriterWrite(&emitter.writer, dec_name);
        var e1: []const u8 = "(v);\n"; bufferedWriterWrite(&emitter.writer, e1);
        bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
        var e2: []const u8 = "std_print(\")\");\n"; bufferedWriterWrite(&emitter.writer, e2);
    } else {
        var e3: []const u8 = "std_print(\"error.UnknownError\");\n"; bufferedWriterWrite(&emitter.writer, e3);
    }
    var h3: []const u8 = "}\n\n"; bufferedWriterWrite(&emitter.writer, h3);
    emitter.indent = saved_indent;
}

// No dependencies: an enum/error set's tables + printer are self-contained.
fn emitNamePrinterRec(emitter: *C89Emitter, emitted: *U32ToU32Map, tid: u32) void {
    if (hash_mod.u32ToU32MapGet(emitted, tid) != null) return;
    hash_mod.u32ToU32MapPut(emitted, tid, @intCast(u32, 1));
    emitNamePrinterDef(emitter, tid);
}

// ============================================================================
// Task 6 (z98-print-formatting): pointer / fn-pointer `{}` and float `{x}`.
//
// Upstream Zig's `{}` on a pointer (`Writer.zig:1337-1352`):
//   - one-pointer to struct/union/tagged/tuple -> delegates to the pointee
//     value printer (depth unchanged: same `max_depth`);
//   - one-pointer to enum -> delegates to the enum `{}` name route;
//   - one-pointer to array -> delegates to slice printing (no Z98 printer;
//     the 3013/3063 residual);
//   - everything else -> `@typeName(child) ++ "@"` + `printInt(addr, 16,
//     .lower)` — NO `0x` prefix (operator ruling R3);
//   - many/c pointers (`{any}` field semantics) -> `printAddress` ONLY, even
//     when the child is an aggregate/enum: the child name is always `@typeName`
//     (container-qualified for named types), so a many-pointer never delegates;
//     aggregate/enum children are the 3063 container-qualification residual
//     (fix round 1 / review Critical 1).
// The compiler knows the child type, so the `T@` prefix is a compile-time C
// string and only the address is runtime (printed through the EXISTING
// std.fmt `printHexU64`; no std_fmt addition -> the 4-MD5 pins stay put).
// `zigPrintNameAppend` reproduces `@typeName` for the child space Z98 can
// express exactly; named struct/enum/union components are a documented
// bounded residual (Zig container-qualifies them, e.g. `main.S`) and the
// validator rejects such pointees with error[3063].
//
// Float `{x}` (`Writer.zig:1572-1720`): a hand-rolled C89 hex-float that
// mirrors Zig's `printFloatHex` bit-for-bit (`0x1.8p0`, `0x0.0p0`,
// `-0x1p1`, denormals, nan/inf). Emitted as two static helpers on demand —
// adding a function to std_fmt.zig would move the four pinned 4-MD5 dumps.
// ============================================================================

const kZigPrintNameCap: usize = 512;

fn zigNamePut(buf: *[kZigPrintNameCap]u8, pos: *usize, s: []const u8) bool {
    if (pos.* + s.len > kZigPrintNameCap) return false;
    var i: usize = @intCast(usize, 0);
    while (i < s.len) : (i += @intCast(usize, 1)) {
        buf[pos.*] = s[i];
        pos.* += @intCast(usize, 1);
    }
    return true;
}

fn zigNamePutU32(buf: *[kZigPrintNameCap]u8, pos: *usize, v: u32) bool {
    var db: [16]u8 = undefined;
    var dl = itoa_mod.itoa(v, db[0..]);
    var ds: usize = @intCast(usize, 15) - @intCast(usize, dl);
    return zigNamePut(buf, pos, db[ds..@intCast(usize, 15)]);
}

fn zigNamePutQuals(buf: *[kZigPrintNameCap]u8, pos: *usize, flags: u8) bool {
    if ((flags & @intCast(u8, 1)) != @intCast(u8, 0)) {
        if (!zigNamePut(buf, pos, "const ")) return false;
    }
    if ((flags & @intCast(u8, 2)) != @intCast(u8, 0)) {
        if (!zigNamePut(buf, pos, "volatile ")) return false;
    }
    return true;
}

// Upstream Zig `@typeName` for the pointer child kinds Z98 can spell exactly.
// Keep in lockstep with lower.zig `printFmtPointeeNameOk` (mirrored predicate).
fn zigPrintNameAppend(emitter: *C89Emitter, tid: u32, depth: u32, buf: *[kZigPrintNameCap]u8, pos: *usize) bool {
    if (depth > 16) return false;
    if (@intCast(usize, tid) >= emitter.registry.types_len) return false;
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    var k = ty.kind;
    if (k == TypeKind.i8_type) { return zigNamePut(buf, pos, "i8"); }
    if (k == TypeKind.i16_type) { return zigNamePut(buf, pos, "i16"); }
    if (k == TypeKind.i32_type) { return zigNamePut(buf, pos, "i32"); }
    if (k == TypeKind.i64_type) { return zigNamePut(buf, pos, "i64"); }
    if (k == TypeKind.u8_type) { return zigNamePut(buf, pos, "u8"); }
    if (k == TypeKind.u16_type) { return zigNamePut(buf, pos, "u16"); }
    if (k == TypeKind.u32_type) { return zigNamePut(buf, pos, "u32"); }
    if (k == TypeKind.u64_type) { return zigNamePut(buf, pos, "u64"); }
    if (k == TypeKind.isize_type) { return zigNamePut(buf, pos, "isize"); }
    if (k == TypeKind.usize_type) { return zigNamePut(buf, pos, "usize"); }
    if (k == TypeKind.c_char_type) { return zigNamePut(buf, pos, "c_char"); }
    if (k == TypeKind.bool_type) { return zigNamePut(buf, pos, "bool"); }
    if (k == TypeKind.f32_type) { return zigNamePut(buf, pos, "f32"); }
    if (k == TypeKind.f64_type) { return zigNamePut(buf, pos, "f64"); }
    if (k == TypeKind.void_type) { return zigNamePut(buf, pos, "void"); }
    if (k == TypeKind.noreturn_type) { return zigNamePut(buf, pos, "noreturn"); }
    if (k == TypeKind.arb_uint_type or k == TypeKind.arb_int_type) {
        if (k == TypeKind.arb_uint_type) {
            if (!zigNamePut(buf, pos, "u")) return false;
        } else {
            if (!zigNamePut(buf, pos, "i")) return false;
        }
        return zigNamePutU32(buf, pos, @intCast(u32, ty.iw));
    }
    if (k == TypeKind.error_set_type) {
        if (@intCast(usize, ty.payload_idx) >= emitter.registry.es_len) return false;
        var esp = emitter.registry.es_items[@intCast(usize, ty.payload_idx)];
        if (@intCast(usize, esp.tags_start) + @intCast(usize, esp.tags_count) > emitter.registry.xn_len) return false;
        if (!zigNamePut(buf, pos, "error{")) return false;
        var ei: usize = @intCast(usize, 0);
        while (ei < @intCast(usize, esp.tags_count)) : (ei += @intCast(usize, 1)) {
            if (ei > @intCast(usize, 0)) {
                if (!zigNamePut(buf, pos, ",")) return false;
            }
            var nid = emitter.registry.xn_items[@intCast(usize, esp.tags_start) + ei];
            var nm = interner_mod.stringInternerGet(emitter.interner, nid);
            if (!zigNamePut(buf, pos, nm)) return false;
        }
        return zigNamePut(buf, pos, "}");
    }
    if (k == TypeKind.optional_type) {
        if (@intCast(usize, ty.payload_idx) >= emitter.registry.opt_len) return false;
        if (!zigNamePut(buf, pos, "?")) return false;
        var op = emitter.registry.opt_items[@intCast(usize, ty.payload_idx)];
        return zigPrintNameAppend(emitter, op.payload, depth + @intCast(u32, 1), buf, pos);
    }
    if (k == TypeKind.error_union_type) {
        if (@intCast(usize, ty.payload_idx) >= emitter.registry.eu_len) return false;
        var ep = emitter.registry.eu_items[@intCast(usize, ty.payload_idx)];
        if (ep.error_set == @intCast(u32, 0)) return false;
        if (!zigPrintNameAppend(emitter, ep.error_set, depth + @intCast(u32, 1), buf, pos)) return false;
        if (!zigNamePut(buf, pos, "!")) return false;
        return zigPrintNameAppend(emitter, ep.payload, depth + @intCast(u32, 1), buf, pos);
    }
    if (k == TypeKind.slice_type) {
        if (@intCast(usize, ty.payload_idx) >= emitter.registry.slice_len) return false;
        if (!zigNamePut(buf, pos, "[]")) return false;
        if (!zigNamePutQuals(buf, pos, ty.flags)) return false;
        var sp = emitter.registry.slice_items[@intCast(usize, ty.payload_idx)];
        return zigPrintNameAppend(emitter, sp.elem, depth + @intCast(u32, 1), buf, pos);
    }
    if (k == TypeKind.array_type) {
        if (@intCast(usize, ty.payload_idx) >= emitter.registry.array_len) return false;
        if (!zigNamePut(buf, pos, "[")) return false;
        var ap = emitter.registry.array_items[@intCast(usize, ty.payload_idx)];
        if (!zigNamePutU32(buf, pos, ap.length)) return false;
        if (!zigNamePut(buf, pos, "]")) return false;
        return zigPrintNameAppend(emitter, ap.elem, depth + @intCast(u32, 1), buf, pos);
    }
    if (k == TypeKind.ptr_type or k == TypeKind.many_ptr_type) {
        if (@intCast(usize, ty.payload_idx) >= emitter.registry.ptr_len) return false;
        if (k == TypeKind.many_ptr_type) {
            if (!zigNamePut(buf, pos, "[*]")) return false;
        } else {
            if (!zigNamePut(buf, pos, "*")) return false;
        }
        if (!zigNamePutQuals(buf, pos, ty.flags)) return false;
        var pp = emitter.registry.ptr_items[@intCast(usize, ty.payload_idx)];
        return zigPrintNameAppend(emitter, pp.base, depth + @intCast(u32, 1), buf, pos);
    }
    if (k == TypeKind.fn_type) {
        if (@intCast(usize, ty.payload_idx) >= emitter.registry.fn_len) return false;
        var fp = emitter.registry.fn_items[@intCast(usize, ty.payload_idx)];
        if (!zigNamePut(buf, pos, "fn (")) return false;
        var pend: usize = @intCast(usize, fp.params_start) + @intCast(usize, fp.params_count);
        if (pend > emitter.registry.xt_len) return false;
        var pi: usize = @intCast(usize, fp.params_start);
        var first: u8 = @intCast(u8, 1);
        while (pi < pend) : (pi += @intCast(usize, 1)) {
            if (first == @intCast(u8, 0)) {
                if (!zigNamePut(buf, pos, ", ")) return false;
            }
            if (!zigPrintNameAppend(emitter, emitter.registry.xt_items[pi], depth + @intCast(u32, 1), buf, pos)) return false;
            first = @intCast(u8, 0);
        }
        if ((fp.flags_packed & type_mod.FN_FLAG_VARIADIC) != @intCast(u8, 0)) {
            if (first == @intCast(u8, 0)) {
                if (!zigNamePut(buf, pos, ", ")) return false;
            }
            if (!zigNamePut(buf, pos, "...")) return false;
        }
        if (!zigNamePut(buf, pos, ")")) return false;
        if ((fp.flags_packed & type_mod.FN_FLAG_STDCALL) != @intCast(u8, 0)) {
            if (!zigNamePut(buf, pos, " callconv(.x86_stdcall)")) return false;
        } else if (fp.is_extern != @intCast(u8, 0)) {
            if (!zigNamePut(buf, pos, " callconv(.c)")) return false;
        }
        if (!zigNamePut(buf, pos, " ")) return false;
        return zigPrintNameAppend(emitter, fp.return_type, depth + @intCast(u32, 1), buf, pos);
    }
    return false;
}

fn emitPtrValueExpr(emitter: *C89Emitter, is_temp: u8, temp: u32, access: []const u8) void {
    if (is_temp != @intCast(u8, 0)) {
        emitValueExpr(emitter, temp, @intCast(u32, 0));
    } else {
        bufferedWriterWrite(&emitter.writer, access);
    }
}

// Print one pointer value (a `.print_val` top-level argument or an aggregate
// field) exactly as upstream Zig does. `is_top` selects the delegation depth:
// Zig's pointer arm passes `max_depth` through unchanged, so a top-level
// pointer delegates at kPrintAggMaxDepth while a field (already at `d - 1`)
// delegates at `d - 1`. The caller has written the leading indentation.
fn emitPtrValuePrint(emitter: *C89Emitter, tid: u32, is_temp: u8, temp: u32, access: []const u8, is_top: u8) void {
    if (type_mod.typeRegistryGetPointeeType(emitter.registry, tid)) |ptid| {
        if (@intCast(usize, ptid) >= emitter.registry.types_len) return;
        // Task 6 fix round 1 (review Critical 1): delegation to a pointee
        // printer is a ONE-POINTER rule (`Writer.zig:1337-1345`). Zig's
        // `.many, .c` arm calls `printAddress`, which prints
        // `@typeName(child)` — container-qualified for named aggregates
        // (`main.S@addr`) — so a many-pointer NEVER delegates; it takes the
        // name route below, and an aggregate/enum child then fails to render
        // and the mirrored validator rejects it `error[3063]`.
        var ptr_kind = emitter.registry.types_items[@intCast(usize, tid)].kind;
        var is_many: u8 = if (ptr_kind == TypeKind.many_ptr_type) @intCast(u8, 1) else @intCast(u8, 0);
        var pk = emitter.registry.types_items[@intCast(usize, ptid)].kind;
        if (is_many == @intCast(u8, 0)) {
            if (printAggKind(pk)) {
                var pname = aggPrinterName(emitter, ptid);
                bufferedWriterWrite(&emitter.writer, pname);
                bufferedWriterWrite(&emitter.writer, "(*(");
                emitPtrValueExpr(emitter, is_temp, temp, access);
                bufferedWriterWrite(&emitter.writer, "), ");
                if (is_top != @intCast(u8, 0)) {
                    emitU64Dec(emitter, @intCast(u64, kPrintAggMaxDepth));
                } else {
                    bufferedWriterWrite(&emitter.writer, "d - 1");
                }
                bufferedWriterWrite(&emitter.writer, ");\n");
                return;
            }
            if (pk == TypeKind.enum_type) {
                var nname = namePrinterName(emitter, ptid);
                bufferedWriterWrite(&emitter.writer, nname);
                bufferedWriterWrite(&emitter.writer, "(*(");
                emitPtrValueExpr(emitter, is_temp, temp, access);
                bufferedWriterWrite(&emitter.writer, "));\n");
                return;
            }
        }
        var nb: [kZigPrintNameCap]u8 = undefined;
        var npos: usize = @intCast(usize, 0);
        // Task 8 (B2): a name-append failure used to return silently, dropping
        // the value with no diagnostic. The validator mirrors the exact byte
        // budget now (`lower.zig printFmtPointeeNameOk`), so this path is the
        // defensive backstop: hard-fail instead of emitting nothing or broken C.
        // Final-review Minor 4: one hoisted message for both guards.
        var name_cap_msg: []const u8 = "print: pointer name exceeds the emission name buffer";
        if (!zigPrintNameAppend(emitter, ptid, @intCast(u32, 0), &nb, &npos)) {
            @panic(name_cap_msg);
        }
        if (!zigNamePut(&nb, &npos, "@")) {
            @panic(name_cap_msg);
        }
        bufferedWriterWrite(&emitter.writer, "std_print(");
        emitCStringLiteral(&emitter.writer, nb[0..npos]);
        bufferedWriterWrite(&emitter.writer, ");\n");
        bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
        var hexfn = stdFmtSourceSymbol(emitter, "printHexU64");
        bufferedWriterWrite(&emitter.writer, hexfn);
        bufferedWriterWrite(&emitter.writer, "((zu64)(unsigned int)(");
        emitPtrValueExpr(emitter, is_temp, temp, access);
        bufferedWriterWrite(&emitter.writer, "));\n");
    }
}

// Hand-rolled C89 hex-float, bit-for-bit upstream Zig `printFloatHex`
// (`Writer.zig:1572-1720`) with no precision option (Z98 `{x}` has none).
fn emitFloatHexHelper(emitter: *C89Emitter, is32: u8) void {
    var dec_fn = stdFmtSourceSymbol(emitter, "printI32");
    if (is32 != @intCast(u8, 0)) {
        bufferedWriterWrite(&emitter.writer, "static void z98_printFloatHex32(float v) {\n");
        bufferedWriterWrite(&emitter.writer, "    union { float f; unsigned int u; } zT_fhx;\n");
        bufferedWriterWrite(&emitter.writer, "    unsigned int zT_bits;\n");
        bufferedWriterWrite(&emitter.writer, "    unsigned int zT_man;\n");
        bufferedWriterWrite(&emitter.writer, "    int zT_exp;\n");
        bufferedWriterWrite(&emitter.writer, "    int zT_i;\n");
        bufferedWriterWrite(&emitter.writer, "    char zT_buf[8];\n");
        bufferedWriterWrite(&emitter.writer, "    zT_fhx.f = v;\n");
        bufferedWriterWrite(&emitter.writer, "    zT_bits = zT_fhx.u;\n");
        bufferedWriterWrite(&emitter.writer, "    zT_man = zT_bits & 0x7FFFFF;\n");
        bufferedWriterWrite(&emitter.writer, "    zT_exp = (int)((zT_bits >> 23) & 0xFF);\n");
        bufferedWriterWrite(&emitter.writer, "    if ((zT_bits >> 31) != 0) { std_print(\"-\"); }\n");
        bufferedWriterWrite(&emitter.writer, "    if (zT_exp == 0xFF) {\n");
        bufferedWriterWrite(&emitter.writer, "        if (zT_man != 0) { std_print(\"nan\"); } else { std_print(\"inf\"); }\n");
        bufferedWriterWrite(&emitter.writer, "        return;\n");
        bufferedWriterWrite(&emitter.writer, "    }\n");
        bufferedWriterWrite(&emitter.writer, "    if (zT_exp == 0 && zT_man == 0) { std_print(\"0x0.0p0\"); return; }\n");
        bufferedWriterWrite(&emitter.writer, "    if (zT_exp == 0) { zT_exp = zT_exp + 1; } else { zT_man = zT_man | 0x800000; }\n");
        bufferedWriterWrite(&emitter.writer, "    zT_man = zT_man << 1;\n");
        bufferedWriterWrite(&emitter.writer, "    for (zT_i = 6; zT_i >= 0; zT_i = zT_i - 1) {\n");
        bufferedWriterWrite(&emitter.writer, "        zT_buf[zT_i] = \"0123456789abcdef\"[(int)(zT_man & 0xF)];\n");
        bufferedWriterWrite(&emitter.writer, "        zT_man = zT_man >> 4;\n");
        bufferedWriterWrite(&emitter.writer, "    }\n");
        bufferedWriterWrite(&emitter.writer, "    std_print(\"0x\");\n");
        bufferedWriterWrite(&emitter.writer, "    std_print_len(zT_buf, 1);\n");
        bufferedWriterWrite(&emitter.writer, "    zT_i = 7;\n");
        bufferedWriterWrite(&emitter.writer, "    while (zT_i > 1 && zT_buf[zT_i - 1] == '0') { zT_i = zT_i - 1; }\n");
        bufferedWriterWrite(&emitter.writer, "    if (zT_i > 1) {\n");
        bufferedWriterWrite(&emitter.writer, "        std_print(\".\");\n");
        bufferedWriterWrite(&emitter.writer, "        std_print_len(zT_buf + 1, (unsigned int)(zT_i - 1));\n");
        bufferedWriterWrite(&emitter.writer, "    }\n");
        bufferedWriterWrite(&emitter.writer, "    std_print(\"p\");\n");
        bufferedWriterWrite(&emitter.writer, "    ");
        bufferedWriterWrite(&emitter.writer, dec_fn);
        bufferedWriterWrite(&emitter.writer, "(zT_exp - 127);\n}\n\n");
    } else {
        bufferedWriterWrite(&emitter.writer, "static void z98_printFloatHex64(double v) {\n");
        bufferedWriterWrite(&emitter.writer, "    union { double f; zu64 u; } zT_fhx;\n");
        bufferedWriterWrite(&emitter.writer, "    zu64 zT_bits;\n");
        bufferedWriterWrite(&emitter.writer, "    zu64 zT_man;\n");
        bufferedWriterWrite(&emitter.writer, "    int zT_exp;\n");
        bufferedWriterWrite(&emitter.writer, "    int zT_i;\n");
        bufferedWriterWrite(&emitter.writer, "    char zT_buf[16];\n");
        bufferedWriterWrite(&emitter.writer, "    zT_fhx.f = v;\n");
        bufferedWriterWrite(&emitter.writer, "    zT_bits = zT_fhx.u;\n");
        bufferedWriterWrite(&emitter.writer, "    zT_man = zT_bits & Z98_U64_C(0xFFFFFFFFFFFFF);\n");
        bufferedWriterWrite(&emitter.writer, "    zT_exp = (int)((zT_bits >> 52) & 0x7FF);\n");
        bufferedWriterWrite(&emitter.writer, "    if ((zT_bits >> 63) != 0) { std_print(\"-\"); }\n");
        bufferedWriterWrite(&emitter.writer, "    if (zT_exp == 0x7FF) {\n");
        bufferedWriterWrite(&emitter.writer, "        if (zT_man != 0) { std_print(\"nan\"); } else { std_print(\"inf\"); }\n");
        bufferedWriterWrite(&emitter.writer, "        return;\n");
        bufferedWriterWrite(&emitter.writer, "    }\n");
        bufferedWriterWrite(&emitter.writer, "    if (zT_exp == 0 && zT_man == 0) { std_print(\"0x0.0p0\"); return; }\n");
        bufferedWriterWrite(&emitter.writer, "    if (zT_exp == 0) { zT_exp = zT_exp + 1; } else { zT_man = zT_man | Z98_U64_C(0x10000000000000); }\n");
        bufferedWriterWrite(&emitter.writer, "    for (zT_i = 13; zT_i >= 0; zT_i = zT_i - 1) {\n");
        bufferedWriterWrite(&emitter.writer, "        zT_buf[zT_i] = \"0123456789abcdef\"[(int)(zT_man & Z98_U64_C(0xF))];\n");
        bufferedWriterWrite(&emitter.writer, "        zT_man = zT_man >> 4;\n");
        bufferedWriterWrite(&emitter.writer, "    }\n");
        bufferedWriterWrite(&emitter.writer, "    std_print(\"0x\");\n");
        bufferedWriterWrite(&emitter.writer, "    std_print_len(zT_buf, 1);\n");
        bufferedWriterWrite(&emitter.writer, "    zT_i = 14;\n");
        bufferedWriterWrite(&emitter.writer, "    while (zT_i > 1 && zT_buf[zT_i - 1] == '0') { zT_i = zT_i - 1; }\n");
        bufferedWriterWrite(&emitter.writer, "    if (zT_i > 1) {\n");
        bufferedWriterWrite(&emitter.writer, "        std_print(\".\");\n");
        bufferedWriterWrite(&emitter.writer, "        std_print_len(zT_buf + 1, (unsigned int)(zT_i - 1));\n");
        bufferedWriterWrite(&emitter.writer, "    }\n");
        bufferedWriterWrite(&emitter.writer, "    std_print(\"p\");\n");
        bufferedWriterWrite(&emitter.writer, "    ");
        bufferedWriterWrite(&emitter.writer, dec_fn);
        bufferedWriterWrite(&emitter.writer, "(zT_exp - 1023);\n}\n\n");
    }
}

fn emitAggPrinterDef(emitter: *C89Emitter, tid: u32) void {
    var reg = emitter.registry;
    var ty = reg.types_items[@intCast(usize, tid)];
    var cname = getCTypeName(reg, emitter.mangler, tid);
    var pname = aggPrinterName(emitter, tid);
    var s0: []const u8 = "static void "; bufferedWriterWrite(&emitter.writer, s0);
    bufferedWriterWrite(&emitter.writer, pname);
    var s1: []const u8 = "("; bufferedWriterWrite(&emitter.writer, s1);
    bufferedWriterWrite(&emitter.writer, cname);
    var s2: []const u8 = " v, int d) {\n"; bufferedWriterWrite(&emitter.writer, s2);
    var saved_indent: u32 = emitter.indent;
    emitter.indent = @intCast(u32, 1);

    // Packed struct / packed union: one scratch local per extracted field.
    var pk_fields: []type_mod.PackedBitField = undefined;
    var have_pk: u8 = @intCast(u8, 0);
    var pk_fstart: usize = @intCast(usize, 0);
    var pk_fcount: usize = @intCast(usize, 0);
    if (ty.kind == TypeKind.packed_union_type) {
        var up = reg.un_items[@intCast(usize, ty.payload_idx)];
        pk_fstart = @intCast(usize, up.fields_start);
        pk_fcount = @intCast(usize, up.fields_count);
        if (type_mod.typeRegistryGetPackedUnionBitFields(reg, tid, &pk_fields)) have_pk = @intCast(u8, 1);
    } else if (ty.kind == TypeKind.struct_type and type_mod.typeRegistryIsPacked(reg, tid)) {
        var sp = reg.st_items[@intCast(usize, ty.payload_idx)];
        pk_fstart = @intCast(usize, sp.fields_start);
        pk_fcount = @intCast(usize, sp.fields_count);
        if (type_mod.typeRegistryGetPackedBitFields(reg, tid, &pk_fields)) have_pk = @intCast(u8, 1);
    }
    if (have_pk != @intCast(u8, 0)) {
        var pki: usize = @intCast(usize, 0);
        while (pki < pk_fcount and pki < pk_fields.len) : (pki += 1) {
            var pfe = reg.fe_items[pk_fstart + pki];
            if (pfe.type_id == type_mod.TYPE_VOID) continue;
            var pscratch = nm_mod.nameManglerMintIndexName(emitter.mangler, "zT_pkf", @intCast(u32, pki));
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
            var pct = getCTypeName(reg, emitter.mangler, pfe.type_id);
            bufferedWriterWrite(&emitter.writer, pct);
            var psb: []const u8 = " "; bufferedWriterWrite(&emitter.writer, psb);
            bufferedWriterWrite(&emitter.writer, pscratch);
            var psemi: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, psemi);
        }
    }

    if (ty.kind == TypeKind.union_type) {
        // Zig: an untagged auto union is never read; it always prints `.{ ... }`.
        aggIndentStmt(emitter, "std_print(\".{ ... }\");\n");
    } else {
        aggIndentStmt(emitter, "if (d <= 0) { std_print(\".{ ... }\"); return; }\n");
        if (ty.kind == TypeKind.struct_type) {
            var sp = reg.st_items[@intCast(usize, ty.payload_idx)];
            var fcount: usize = @intCast(usize, sp.fields_count);
            aggIndentStmt(emitter, "std_print(\".{\");\n");
            var fidx: usize = @intCast(usize, 0);
            var first: u8 = @intCast(u8, 1);
            while (fidx < fcount) : (fidx += 1) {
                var fe = reg.fe_items[@intCast(usize, sp.fields_start) + fidx];
                if (fe.type_id == type_mod.TYPE_VOID) continue;
                var fname = interner_mod.stringInternerGet(emitter.interner, fe.name_id);
                bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
                var s_pre: []const u8 = "std_print("; bufferedWriterWrite(&emitter.writer, s_pre);
                var s_lit = cStrLiteralOpen(&emitter.writer, kStrEscBlob);
                if (first != @intCast(u8, 0)) {
                    var fs: []const u8 = " ."; cStrLiteralWriteFixed(&s_lit, fs);
                } else {
                    var fs2: []const u8 = ", ."; cStrLiteralWriteFixed(&s_lit, fs2);
                }
                cStrLiteralWriteString(&s_lit, fname);
                var feq: []const u8 = " = "; cStrLiteralWriteFixed(&s_lit, feq);
                cStrLiteralClose(&s_lit);
                var s_post: []const u8 = ");\n"; bufferedWriterWrite(&emitter.writer, s_post);
                if (have_pk != @intCast(u8, 0)) {
                    var fscratch = nm_mod.nameManglerMintIndexName(emitter.mangler, "zT_pkf", @intCast(u32, fidx));
                    if (fidx < pk_fields.len) {
                        var pkf = pk_fields[fidx];
                        var fsig: u8 = @intCast(u8, 0);
                        if (fe.type_id < @intCast(u32, reg.types_len)) {
                            if (type_mod.typeRegistryIntIsSigned(reg, fe.type_id)) fsig = @intCast(u8, 1);
                        }
                        var vbase_s: []const u8 = "v";
                        emitPackedLoadBitfield(emitter, fscratch, vbase_s, @intCast(u8, 0), pkf.bit_offset, @intCast(u32, pkf.bit_width), fsig);
                    }
                    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
                    emitAggValue(emitter, fe.type_id, fscratch);
                } else {
                    var abuf: [kAggAccessCap]u8 = undefined;
                    var ap = aggAccessAppend(&abuf, @intCast(usize, 0), "v.");
                    ap = aggAccessAppend(&abuf, ap, nm_mod.nameManglerMintField(emitter.mangler, fe.name_id, tid));
                    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
                    emitAggValue(emitter, fe.type_id, abuf[0..ap]);
                }
                first = @intCast(u8, 0);
            }
            aggIndentStmt(emitter, "std_print(\" }\");\n");
        } else if (ty.kind == TypeKind.tuple_type) {
            var tup = reg.tup_items[@intCast(usize, ty.payload_idx)];
            var ecount: usize = @intCast(usize, tup.elems_count);
            aggIndentStmt(emitter, "std_print(\".{\");\n");
            var ei: usize = @intCast(usize, 0);
            while (ei < ecount) : (ei += 1) {
                var et = reg.xt_items[@intCast(usize, tup.elems_start) + ei];
                if (ei == @intCast(usize, 0)) {
                    aggIndentStmt(emitter, "std_print(\" \");\n");
                } else {
                    aggIndentStmt(emitter, "std_print(\", \");\n");
                }
                var abuf: [kAggAccessCap]u8 = undefined;
                var ap = aggAccessAppend(&abuf, @intCast(usize, 0), "v._");
                ap = aggAccessAppendIndex(&abuf, ap, @intCast(u32, ei));
                bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
                emitAggValue(emitter, et, abuf[0..ap]);
            }
            aggIndentStmt(emitter, "std_print(\" }\");\n");
        } else if (ty.kind == TypeKind.packed_union_type) {
            var up = reg.un_items[@intCast(usize, ty.payload_idx)];
            var fcount: usize = @intCast(usize, up.fields_count);
            if (fcount == @intCast(usize, 0)) {
                aggIndentStmt(emitter, "std_print(\".{}\");\n");
            } else {
                aggIndentStmt(emitter, "std_print(\".{ \");\n");
                var fidx: usize = @intCast(usize, 0);
                while (fidx < fcount) : (fidx += 1) {
                    var fe = reg.fe_items[@intCast(usize, up.fields_start) + fidx];
                    if (fe.type_id == type_mod.TYPE_VOID) continue;
                    var fname = interner_mod.stringInternerGet(emitter.interner, fe.name_id);
                    if (fidx != @intCast(usize, 0)) {
                        aggIndentStmt(emitter, "std_print(\", \");\n");
                    }
                    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
                    var pu_pre: []const u8 = "std_print("; bufferedWriterWrite(&emitter.writer, pu_pre);
                    var pu_lit = cStrLiteralOpen(&emitter.writer, kStrEscBlob);
                    var fs: []const u8 = "."; cStrLiteralWriteFixed(&pu_lit, fs);
                    cStrLiteralWriteString(&pu_lit, fname);
                    var feq: []const u8 = " = "; cStrLiteralWriteFixed(&pu_lit, feq);
                    cStrLiteralClose(&pu_lit);
                    var pu_post: []const u8 = ");\n"; bufferedWriterWrite(&emitter.writer, pu_post);
                    var fscratch = nm_mod.nameManglerMintIndexName(emitter.mangler, "zT_pkf", @intCast(u32, fidx));
                    if (have_pk != @intCast(u8, 0) and fidx < pk_fields.len) {
                        var pkf = pk_fields[fidx];
                        var fsig2: u8 = @intCast(u8, 0);
                        if (fe.type_id < @intCast(u32, reg.types_len)) {
                            if (type_mod.typeRegistryIntIsSigned(reg, fe.type_id)) fsig2 = @intCast(u8, 1);
                        }
                        var vbase_u: []const u8 = "v";
                        emitPackedLoadBitfield(emitter, fscratch, vbase_u, @intCast(u8, 0), pkf.bit_offset, @intCast(u32, pkf.bit_width), fsig2);
                    }
                    bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
                    emitAggValue(emitter, fe.type_id, fscratch);
                }
                aggIndentStmt(emitter, "std_print(\" }\");\n");
            }
        } else if (ty.kind == TypeKind.tagged_union_type) {
            var tp = reg.tu_items[@intCast(usize, ty.payload_idx)];
            var fcount: usize = @intCast(usize, tp.fields_count);
            aggIndentStmt(emitter, "std_print(\".{ .\");\n");
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
            var sw0: []const u8 = "switch (v.tag) {\n"; bufferedWriterWrite(&emitter.writer, sw0);
            var fidx: usize = @intCast(usize, 0);
            while (fidx < fcount) : (fidx += 1) {
                var fe = reg.fe_items[@intCast(usize, tp.fields_start) + fidx];
                if (fe.type_id == type_mod.TYPE_VOID) continue;
                var fname = interner_mod.stringInternerGet(emitter.interner, fe.name_id);
                bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
                var cs: []const u8 = "case "; bufferedWriterWrite(&emitter.writer, cs);
                var cb: [16]u8 = undefined;
                var cbl = itoa_mod.itoa(@intCast(u32, fidx), cb[0..]);
                var cbs: usize = @intCast(usize, 15) - @intCast(usize, cbl);
                bufferedWriterWrite(&emitter.writer, cb[cbs..@intCast(usize, 15)]);
                var cc: []const u8 = ":\n"; bufferedWriterWrite(&emitter.writer, cc);
                bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
                var tu_pre: []const u8 = "std_print("; bufferedWriterWrite(&emitter.writer, tu_pre);
                var tu_lit = cStrLiteralOpen(&emitter.writer, kStrEscBlob);
                cStrLiteralWriteString(&tu_lit, fname);
                var neq: []const u8 = " = "; cStrLiteralWriteFixed(&tu_lit, neq);
                cStrLiteralClose(&tu_lit);
                var tu_post: []const u8 = ");\n"; bufferedWriterWrite(&emitter.writer, tu_post);
                var abuf: [kAggAccessCap]u8 = undefined;
                var ap = aggAccessAppend(&abuf, @intCast(usize, 0), "v.payload.");
                ap = aggAccessAppend(&abuf, ap, nm_mod.nameManglerMintMember(emitter.mangler, fe.name_id, tid));
                ap = aggAccessAppend(&abuf, ap, "._0");
                bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
                emitAggValue(emitter, fe.type_id, abuf[0..ap]);
                bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
                var brk: []const u8 = "break;\n"; bufferedWriterWrite(&emitter.writer, brk);
            }
            bufferedWriterWriteIndent(&emitter.writer, @intCast(u32, 1));
            var sw1: []const u8 = "}\n"; bufferedWriterWrite(&emitter.writer, sw1);
            aggIndentStmt(emitter, "std_print(\" }\");\n");
        }
    }
    var s3: []const u8 = "}\n\n"; bufferedWriterWrite(&emitter.writer, s3);
    emitter.indent = saved_indent;
}

fn emitAggPrinterRec(emitter: *C89Emitter, emitted: *U32ToU32Map, visiting: *U32ToU32Map, tid: u32) void {
    if (hash_mod.u32ToU32MapGet(emitted, tid) != null) return;
    if (hash_mod.u32ToU32MapGet(visiting, tid) != null) return;
    hash_mod.u32ToU32MapPut(visiting, tid, @intCast(u32, 1));
    var reg = emitter.registry;
    if (@intCast(usize, tid) < reg.types_len) {
        var ty = reg.types_items[@intCast(usize, tid)];
        if (ty.kind == TypeKind.struct_type) {
            var sp = reg.st_items[@intCast(usize, ty.payload_idx)];
            var i: usize = @intCast(usize, 0);
            while (i < @intCast(usize, sp.fields_count)) : (i += 1) {
                var ft = reg.fe_items[@intCast(usize, sp.fields_start) + i].type_id;
                emitFieldPrinterRec(emitter, emitted, visiting, ft);
            }
        } else if (ty.kind == TypeKind.tagged_union_type) {
            var tp = reg.tu_items[@intCast(usize, ty.payload_idx)];
            var i: usize = @intCast(usize, 0);
            while (i < @intCast(usize, tp.fields_count)) : (i += 1) {
                var ft = reg.fe_items[@intCast(usize, tp.fields_start) + i].type_id;
                emitFieldPrinterRec(emitter, emitted, visiting, ft);
            }
        } else if (ty.kind == TypeKind.packed_union_type) {
            var up = reg.un_items[@intCast(usize, ty.payload_idx)];
            var i: usize = @intCast(usize, 0);
            while (i < @intCast(usize, up.fields_count)) : (i += 1) {
                var ft = reg.fe_items[@intCast(usize, up.fields_start) + i].type_id;
                emitFieldPrinterRec(emitter, emitted, visiting, ft);
            }
        } else if (ty.kind == TypeKind.tuple_type) {
            var tup = reg.tup_items[@intCast(usize, ty.payload_idx)];
            var i: usize = @intCast(usize, 0);
            while (i < @intCast(usize, tup.elems_count)) : (i += 1) {
                var et = reg.xt_items[@intCast(usize, tup.elems_start) + i];
                emitFieldPrinterRec(emitter, emitted, visiting, et);
            }
        }
    }
    emitAggPrinterDef(emitter, tid);
    hash_mod.u32ToU32MapPut(emitted, tid, @intCast(u32, 1));
}

// Task 5 (z98-print-formatting): emit the printer a field/element needs before
// its container printer. Aggregates recurse; enum/error-set fields root the
// generated name-table printer (there are no dependencies below those).
fn emitFieldPrinterRec(emitter: *C89Emitter, emitted: *U32ToU32Map, visiting: *U32ToU32Map, ft: u32) void {
    if (@intCast(usize, ft) >= emitter.registry.types_len) return;
    var fk = emitter.registry.types_items[@intCast(usize, ft)].kind;
    if (printAggKind(fk)) {
        emitAggPrinterRec(emitter, emitted, visiting, ft);
    } else if (printNameRouteKind(fk)) {
        emitNamePrinterRec(emitter, emitted, ft);
    } else if (fk == TypeKind.ptr_type or fk == TypeKind.many_ptr_type) {
        // Task 6: a pointer field that delegates to its pointee needs the
        // pointee's generated printer (aggregate) or name printer (enum).
        if (type_mod.typeRegistryGetPointeeType(emitter.registry, ft)) |ptid| {
            if (@intCast(usize, ptid) < emitter.registry.types_len) {
                var pk = emitter.registry.types_items[@intCast(usize, ptid)].kind;
                if (printAggKind(pk)) {
                    emitAggPrinterRec(emitter, emitted, visiting, ptid);
                } else if (pk == TypeKind.enum_type) {
                    emitNamePrinterRec(emitter, emitted, ptid);
                }
            }
        }
    }
}

fn collectPrintRoots(emitter: *C89Emitter, roots: *U32ToU32Map) void {
    var i: usize = @intCast(usize, 0);
    while (i < emitter.fn_slots_len) : (i += @intCast(usize, 1)) {
        var f = faultIn(emitter, i);
        var bi: usize = @intCast(usize, 0);
        while (bi < f.blocks.len) : (bi += @intCast(usize, 1)) {
            var bb = &f.blocks.items[bi];
            var ii: usize = @intCast(usize, 0);
            while (ii < bb.insts.len) : (ii += @intCast(usize, 1)) {
                switch (bb.insts.items[ii]) {
                    .print_val => |pv| {
                        if (@intCast(usize, pv.type_id) < emitter.registry.types_len) {
                            var rk = emitter.registry.types_items[@intCast(usize, pv.type_id)].kind;
                            // Task 5: enum/error-set name printers are rooted only
                            // by the bare `{}` form (an explicit enum `{d}`/`{x}`
                            // stays on the numeric route).
                            if (printAggKind(rk)) {
                                hash_mod.u32ToU32MapPut(roots, pv.type_id, @intCast(u32, 1));
                            } else if (printNameRouteKind(rk) and pv.implicit != @intCast(u8, 0)) {
                                hash_mod.u32ToU32MapPut(roots, pv.type_id, @intCast(u32, 1));
                            } else if (rk == TypeKind.ptr_type or rk == TypeKind.many_ptr_type) {
                                // Task 6: a pointer argument that delegates to its
                                // pointee roots the pointee aggregate / enum-name
                                // printer.
                                if (type_mod.typeRegistryGetPointeeType(emitter.registry, pv.type_id)) |ptid| {
                                    if (@intCast(usize, ptid) < emitter.registry.types_len) {
                                        var pk = emitter.registry.types_items[@intCast(usize, ptid)].kind;
                                        if (printAggKind(pk)) {
                                            hash_mod.u32ToU32MapPut(roots, ptid, @intCast(u32, 1));
                                        } else if (pk == TypeKind.enum_type) {
                                            hash_mod.u32ToU32MapPut(roots, ptid, @intCast(u32, 1));
                                        }
                                    }
                                }
                            } else if ((rk == TypeKind.f32_type or rk == TypeKind.f64_type) and pv.fmt == @intCast(u8, 'x')) {
                                // Task 6: float `{x}` needs the hand-rolled C89
                                // hex-float helper (emitted below, on demand).
                                if (rk == TypeKind.f32_type) {
                                    emitter.need_fhex32 = @intCast(u8, 1);
                                } else {
                                    emitter.need_fhex64 = @intCast(u8, 1);
                                }
                            }
                        }
                    },
                    else => {},
                }
            }
        }
    }
}

// Emit the generated printers for every aggregate printed by the current
// function-slot window (one module in the --output-dir path, all modules in the
// single-file path).
pub fn emitGeneratedPrinters(emitter: *C89Emitter) void {
    var roots = hash_mod.u32ToU32MapInit(emitter.persist_alloc);
    collectPrintRoots(emitter, &roots);
    if (roots.count == @intCast(usize, 0) and emitter.need_fhex32 == @intCast(u8, 0) and emitter.need_fhex64 == @intCast(u8, 0)) return;
    // Task 6: the float `{x}` helpers are static and self-contained; they are
    // emitted before any printer/function body that could call them.
    if (emitter.need_fhex32 != @intCast(u8, 0)) emitFloatHexHelper(emitter, @intCast(u8, 1));
    if (emitter.need_fhex64 != @intCast(u8, 0)) emitFloatHexHelper(emitter, @intCast(u8, 0));
    if (roots.count == @intCast(usize, 0)) return;
    var emitted = hash_mod.u32ToU32MapInit(emitter.persist_alloc);
    var visiting = hash_mod.u32ToU32MapInit(emitter.persist_alloc);
    var ti: u32 = @intCast(u32, 0);
    while (@intCast(usize, ti) < emitter.registry.types_len) : (ti += 1) {
        if (hash_mod.u32ToU32MapGet(&roots, ti) == null) continue;
        var rk = emitter.registry.types_items[@intCast(usize, ti)].kind;
        if (printAggKind(rk)) {
            emitAggPrinterRec(emitter, &emitted, &visiting, ti);
        } else {
            // Task 5: enum / error-set name printer (no dependencies).
            emitNamePrinterRec(emitter, &emitted, ti);
        }
    }
}

fn emitNeededTupleRec(emitter: *C89Emitter, seen: *U32ToU32Map, tid: u32) void {
    var reg = emitter.registry;
    if (@intCast(usize, tid) >= reg.types_len) return;
    var ty = reg.types_items[@intCast(usize, tid)];
    if (ty.kind != TypeKind.tuple_type) return;
    var tup = reg.tup_items[@intCast(usize, ty.payload_idx)];
    var i: usize = @intCast(usize, 0);
    while (i < @intCast(usize, tup.elems_count)) : (i += @intCast(usize, 1)) {
        var et = reg.xt_items[@intCast(usize, tup.elems_start) + i];
        if (@intCast(usize, et) < reg.types_len) {
            if (reg.types_items[@intCast(usize, et)].kind == TypeKind.tuple_type and
                hash_mod.u32ToU32MapGet(&emitter.classif.needed_tuple_set, et) != null) {
                emitNeededTupleRec(emitter, seen, et);
            }
        }
    }
    emitTypeDefOnce(emitter, tid, seen, @intCast(u8, 1));
}

// Emit the tuple typedefs for the needed set, dependency-first. Called at the
// end of both type-emission paths (single-file and shared header) as a fallback
// for tuples not reached at their sorted position (e.g. pointer-only tuples).
// `seen` is the path's type-emission dedupe map, shared with the sorted loops
// so a tuple already emitted there (FB: aggregates that embed a tuple by value
// need the tuple's typedef earlier than this trailing pass) is not duplicated.
pub fn emitNeededTupleTypes(emitter: *C89Emitter, seen: *U32ToU32Map) void {
    if (emitter.classif.needed_tuple_set.count == @intCast(usize, 0)) return;
    var ti: u32 = @intCast(u32, 0);
    while (@intCast(usize, ti) < emitter.registry.types_len) : (ti += 1) {
        if (hash_mod.u32ToU32MapGet(&emitter.classif.needed_tuple_set, ti) == null) continue;
        emitNeededTupleRec(emitter, seen, ti);
    }
}

// FB (D4): emit a needed tuple at its topological position. The TST sort
// already orders a tuple before any aggregate that embeds it by value (and
// after a struct that a tuple embeds), so the type-definition loops call this
// for every needed tuple they reach. Without it a struct field of tuple type
// emitted before the tuple typedef (gcc: unknown type name).
fn emitNeededTupleAt(emitter: *C89Emitter, tid: u32, seen: *U32ToU32Map) void {
    if (hash_mod.u32ToU32MapGet(&emitter.classif.needed_tuple_set, tid) == null) return;
    if (@intCast(usize, tid) >= emitter.registry.types_len) return;
    if (emitter.registry.types_items[@intCast(usize, tid)].kind != TypeKind.tuple_type) return;
    emitTypeDeps(emitter, tid, seen, @intCast(u8, 1));
    emitTypeDefOnce(emitter, tid, seen, @intCast(u8, 1));
}

// D7-5: the three former string-escape truth tables, unified behind an explicit
// mode. `kStrEscFull`: full C literal (`\n \t \r \\ \"`, raw >=32, `.` below);
// `kStrEscConst`: `.string_const` (`\n \t \r`, `\\`/`\"`, every other byte raw,
// including controls); `kStrEscBlob`: `emitNameBlob` (`\\`/`\"`, printable
// 32..126 raw, `.` otherwise). `CStrLiteralWriter` streams fixed fragments and
// escaped source strings through one shared chunk boundary; `emitCStringLiteralEx`,
// `emitNameBlob`, and the aggregate-printer name sites wrap them in adjacent
// C89 literals, each at most kCStringChunkBytes emitted bytes.
const kStrEscFull: u8 = @intCast(u8, 0);
const kStrEscConst: u8 = @intCast(u8, 1);
const kStrEscBlob: u8 = @intCast(u8, 2);

// OWC silently truncates a single C string literal longer than 65535 bytes to
// `len - 65535` stored bytes. Chunk at emitted-byte boundaries so every token
// stays far below that limit; C89 adjacent-literal concatenation preserves the
// exact byte sequence and the existing `.len` values.
const kCStringChunkBytes: usize = @intCast(usize, 4096);

fn emitCStringByte(writer: *BufferedWriter, c: u8, mode: u8) void {
    if (c == @intCast(u8, 92)) { var esc: []const u8 = "\\\\"; bufferedWriterWrite(writer, esc); }
    else if (c == @intCast(u8, 34)) { var esc: []const u8 = "\\\""; bufferedWriterWrite(writer, esc); }
    else if (mode == kStrEscBlob) {
        if (c >= @intCast(u8, 32) and c < @intCast(u8, 127)) { bufferedWriterWriteByte(writer, c); }
        else { var esc: []const u8 = "."; bufferedWriterWrite(writer, esc); }
    }
    else if (c == @intCast(u8, 10)) { var esc: []const u8 = "\\n"; bufferedWriterWrite(writer, esc); }
    else if (c == @intCast(u8, 9)) { var esc: []const u8 = "\\t"; bufferedWriterWrite(writer, esc); }
    else if (c == @intCast(u8, 13)) { var esc: []const u8 = "\\r"; bufferedWriterWrite(writer, esc); }
    else if (c >= @intCast(u8, 32)) { bufferedWriterWriteByte(writer, c); }
    else if (mode == kStrEscConst) { bufferedWriterWriteByte(writer, c); }
    else { var esc: []const u8 = "."; bufferedWriterWrite(writer, esc); }
}

// Emitted length of one escaped byte: 2 for `\\` / `\"` / `\n` / `\t` / `\r`,
// 1 for every other representation.
fn emitCStringByteLen(c: u8, mode: u8) usize {
    if (c == @intCast(u8, 92) or c == @intCast(u8, 34)) return @intCast(usize, 2);
    if (mode == kStrEscBlob) return @intCast(usize, 1);
    if (c == @intCast(u8, 10) or c == @intCast(u8, 9) or c == @intCast(u8, 13)) return @intCast(usize, 2);
    return @intCast(usize, 1);
}

const CStrLiteralWriter = struct {
    writer: *BufferedWriter,
    mode: u8,
    chunk_len: usize,
};

fn cStrLiteralOpen(writer: *BufferedWriter, mode: u8) CStrLiteralWriter {
    var q: []const u8 = "\"";
    bufferedWriterWrite(writer, q);
    return CStrLiteralWriter{ .writer = writer, .mode = mode, .chunk_len = @intCast(usize, 0) };
}

fn cStrLiteralSplit(lit: *CStrLiteralWriter, next_len: usize) void {
    if (lit.chunk_len > @intCast(usize, 0) and lit.chunk_len + next_len > kCStringChunkBytes) {
        var sep: []const u8 = "\" \"";
        bufferedWriterWrite(lit.writer, sep);
        lit.chunk_len = @intCast(usize, 0);
    }
}

fn cStrLiteralWriteFixed(lit: *CStrLiteralWriter, frag: []const u8) void {
    var i: usize = @intCast(usize, 0);
    while (i < frag.len) : (i += @intCast(usize, 1)) {
        cStrLiteralSplit(lit, @intCast(usize, 1));
        bufferedWriterWriteByte(lit.writer, frag[i]);
        lit.chunk_len += @intCast(usize, 1);
    }
}

fn cStrLiteralWriteString(lit: *CStrLiteralWriter, str: []const u8) void {
    var i: usize = @intCast(usize, 0);
    while (i < str.len) : (i += @intCast(usize, 1)) {
        var c = str[i];
        var clen = emitCStringByteLen(c, lit.mode);
        cStrLiteralSplit(lit, clen);
        emitCStringByte(lit.writer, c, lit.mode);
        lit.chunk_len += clen;
    }
}

fn cStrLiteralClose(lit: *CStrLiteralWriter) void {
    var q: []const u8 = "\"";
    bufferedWriterWrite(lit.writer, q);
}

fn emitCStringLiteralEx(writer: *BufferedWriter, str: []const u8, mode: u8) void {
    var lit = cStrLiteralOpen(writer, mode);
    cStrLiteralWriteString(&lit, str);
    cStrLiteralClose(&lit);
}

fn emitCStringLiteral(writer: *BufferedWriter, str: []const u8) void {
    emitCStringLiteralEx(writer, str, kStrEscFull);
}

 fn resolveTempName(emitter: *C89Emitter, temp_id: u32) []const u8 {
     var rti: u32 = emitter.fl_count;
     while (rti > @intCast(u32, 0)) { rti = rti - @intCast(u32, 1); if (emitter.fl_temps[@intCast(usize, rti)] == temp_id) {
         var rst_m: []const u8 = "RST:t"; pal.markerWrite(rst_m);
         var rst_tb: [10]u8 = undefined; var rst_tl = itoa_mod.itoa(temp_id, rst_tb[0..]); var rst_ts: usize = @intCast(usize, 9) - @intCast(usize, rst_tl); pal.markerWrite(rst_tb[rst_ts..@intCast(usize, 9)]);
         var rst_nm: []const u8 = "N"; pal.markerWriteInt(rst_nm, emitter.fl_name_ids[@intCast(usize, rti)]);
         return nm_mod.nameManglerMintLocal(emitter.mangler, emitter.fl_name_ids[@intCast(usize, rti)], emitter.current_fn_scope); } }
     var tgn_r = hash_mod.u32ToU32MapGet(&emitter.temp_global_map, temp_id);
     if (tgn_r) |tgi| {
         return interner_mod.stringInternerGet(emitter.interner, tgi);
     }
     var vflow_rnt: []const u8 = "VFLOW:rnt"; pal.markerWriteInt(vflow_rnt, temp_id);
     return nm_mod.nameManglerMintTemp(emitter.mangler, temp_id);
 }

 fn emitPalWriteCall(emitter: *C89Emitter, ptr: u32, len: u32, is_stdout: u8) void {
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var f0: []const u8 = "pal_print_stdout(";
    if (is_stdout == @intCast(u8, 0)) {
        var fserr: []const u8 = "pal_print_stderr(";
        f0 = fserr;
    }
    bufferedWriterWrite(&emitter.writer, f0);
    var fp = resolveTempName(emitter, ptr);
    bufferedWriterWrite(&emitter.writer, fp);
    var f1: []const u8 = ", ";
    bufferedWriterWrite(&emitter.writer, f1);
    var fl = resolveTempName(emitter, len);
    bufferedWriterWrite(&emitter.writer, fl);
    var f2: []const u8 = ");\n";
    bufferedWriterWrite(&emitter.writer, f2);
 }

 fn emitConsoleClear(emitter: *C89Emitter) void {
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl0: []const u8 = "#ifdef _WIN32\n";
    bufferedWriterWrite(&emitter.writer, ccl0);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl1: []const u8 = "{ HANDLE hOut = GetStdHandle(STD_OUTPUT_HANDLE);\n";
    bufferedWriterWrite(&emitter.writer, ccl1);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl2: []const u8 = "CONSOLE_SCREEN_BUFFER_INFO csbi;\n";
    bufferedWriterWrite(&emitter.writer, ccl2);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl3: []const u8 = "DWORD count;\n";
    bufferedWriterWrite(&emitter.writer, ccl3);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl4: []const u8 = "DWORD cellCount;\n";
    bufferedWriterWrite(&emitter.writer, ccl4);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl5: []const u8 = "COORD homeCoords = { 0, 0 };\n";
    bufferedWriterWrite(&emitter.writer, ccl5);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl6: []const u8 = "if (hOut != INVALID_HANDLE_VALUE && GetConsoleScreenBufferInfo(hOut, &csbi)) {\n";
    bufferedWriterWrite(&emitter.writer, ccl6);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl7: []const u8 = "cellCount = csbi.dwSize.X * csbi.dwSize.Y;\n";
    bufferedWriterWrite(&emitter.writer, ccl7);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl8: []const u8 = "FillConsoleOutputCharacter(hOut, (TCHAR)' ', cellCount, homeCoords, &count);\n";
    bufferedWriterWrite(&emitter.writer, ccl8);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl9: []const u8 = "FillConsoleOutputAttribute(hOut, csbi.wAttributes, cellCount, homeCoords, &count);\n";
    bufferedWriterWrite(&emitter.writer, ccl9);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl10: []const u8 = "SetConsoleCursorPosition(hOut, homeCoords);\n";
    bufferedWriterWrite(&emitter.writer, ccl10);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl11: []const u8 = "} }\n";
    bufferedWriterWrite(&emitter.writer, ccl11);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl12: []const u8 = "#elif defined(__WATCOMC__)\n";
    bufferedWriterWrite(&emitter.writer, ccl12);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl13: []const u8 = "std_print_len(\"\\x1b[2J\\x1b[H\", 7);\n";
    bufferedWriterWrite(&emitter.writer, ccl13);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl14: []const u8 = "#else\n";
    bufferedWriterWrite(&emitter.writer, ccl14);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, ccl13);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var ccl15: []const u8 = "#endif\n";
    bufferedWriterWrite(&emitter.writer, ccl15);
 }

 fn emitConsoleGotoxy(emitter: *C89Emitter, x: u32, y: u32) void {
    var cx = resolveTempName(emitter, x);
    var cy = resolveTempName(emitter, y);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cg0: []const u8 = "#ifdef _WIN32\n";
    bufferedWriterWrite(&emitter.writer, cg0);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cg1: []const u8 = "{ COORD c;\n";
    bufferedWriterWrite(&emitter.writer, cg1);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cg2: []const u8 = "c.X = (SHORT)(int)(";
    bufferedWriterWrite(&emitter.writer, cg2);
    bufferedWriterWrite(&emitter.writer, cx);
    var cg3: []const u8 = "); c.Y = (SHORT)(int)(";
    bufferedWriterWrite(&emitter.writer, cg3);
    bufferedWriterWrite(&emitter.writer, cy);
    var cg4: []const u8 = "); SetConsoleCursorPosition(GetStdHandle(STD_OUTPUT_HANDLE), c); }\n";
    bufferedWriterWrite(&emitter.writer, cg4);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cg5: []const u8 = "#elif defined(__WATCOMC__)\n";
    bufferedWriterWrite(&emitter.writer, cg5);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cg6: []const u8 = "{ char buf[32]; int len = sprintf(buf, \"\\x1b[%d;%dH\", (int)(";
    bufferedWriterWrite(&emitter.writer, cg6);
    bufferedWriterWrite(&emitter.writer, cy);
    var cg7: []const u8 = ") + 1, (int)(";
    bufferedWriterWrite(&emitter.writer, cg7);
    bufferedWriterWrite(&emitter.writer, cx);
    var cg8: []const u8 = ") + 1); std_print_len(buf, (unsigned int)len); }\n";
    bufferedWriterWrite(&emitter.writer, cg8);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cg9: []const u8 = "#else\n";
    bufferedWriterWrite(&emitter.writer, cg9);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, cg6);
    bufferedWriterWrite(&emitter.writer, cy);
    bufferedWriterWrite(&emitter.writer, cg7);
    bufferedWriterWrite(&emitter.writer, cx);
    bufferedWriterWrite(&emitter.writer, cg8);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cg10: []const u8 = "#endif\n";
    bufferedWriterWrite(&emitter.writer, cg10);
 }

 fn emitConsoleSetColor(emitter: *C89Emitter, fg: u32, bg: u32) void {
    var cf = resolveTempName(emitter, fg);
    var cb = resolveTempName(emitter, bg);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cc0: []const u8 = "#ifdef _WIN32\n";
    bufferedWriterWrite(&emitter.writer, cc0);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cc1: []const u8 = "SetConsoleTextAttribute(GetStdHandle(STD_OUTPUT_HANDLE), (WORD)(((int)(";
    bufferedWriterWrite(&emitter.writer, cc1);
    bufferedWriterWrite(&emitter.writer, cf);
    var cc2: []const u8 = ") & 0x0F) | (((int)(";
    bufferedWriterWrite(&emitter.writer, cc2);
    bufferedWriterWrite(&emitter.writer, cb);
    var cc3: []const u8 = ") & 0x0F) << 4)));\n";
    bufferedWriterWrite(&emitter.writer, cc3);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cc4: []const u8 = "#elif defined(__WATCOMC__)\n";
    bufferedWriterWrite(&emitter.writer, cc4);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cc5: []const u8 = "{ static const char* fg_ansi[] = {\"30\",\"34\",\"32\",\"36\",\"31\",\"35\",\"33\",\"37\",\"90\",\"94\",\"92\",\"96\",\"91\",\"95\",\"93\",\"97\"};\n";
    bufferedWriterWrite(&emitter.writer, cc5);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cc6: []const u8 = "static const char* bg_ansi[] = {\"40\",\"44\",\"42\",\"46\",\"41\",\"45\",\"43\",\"47\",\"100\",\"104\",\"102\",\"106\",\"101\",\"105\",\"103\",\"107\"};\n";
    bufferedWriterWrite(&emitter.writer, cc6);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cc7: []const u8 = "char buf[64];\n";
    bufferedWriterWrite(&emitter.writer, cc7);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cc8: []const u8 = "int len = sprintf(buf, \"\\x1b[%s;%sm\", fg_ansi[(int)(";
    bufferedWriterWrite(&emitter.writer, cc8);
    bufferedWriterWrite(&emitter.writer, cf);
    var cc9: []const u8 = ") & 0x0F], bg_ansi[(int)(";
    bufferedWriterWrite(&emitter.writer, cc9);
    bufferedWriterWrite(&emitter.writer, cb);
    var cc10: []const u8 = ") & 0x0F]); std_print_len(buf, (unsigned int)len); }\n";
    bufferedWriterWrite(&emitter.writer, cc10);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cc11: []const u8 = "#else\n";
    bufferedWriterWrite(&emitter.writer, cc11);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, cc5);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, cc6);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, cc7);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, cc8);
    bufferedWriterWrite(&emitter.writer, cf);
    bufferedWriterWrite(&emitter.writer, cc9);
    bufferedWriterWrite(&emitter.writer, cb);
    bufferedWriterWrite(&emitter.writer, cc10);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    var cc12: []const u8 = "#endif\n";
    bufferedWriterWrite(&emitter.writer, cc12);
 }

fn bfWriteU32(writer: *BufferedWriter, value: u32) void {
    var b: [16]u8 = undefined;
    var bl = itoa_mod.itoa(value, b[0..]);
    var bs: usize = @intCast(usize, 15) - @intCast(usize, bl);
    bufferedWriterWrite(writer, b[bs .. bs + @intCast(usize, bl)]);
}

// D7-4: emit the comma-joined argument list for a call, reproducing the exact
// bytes shared by every `.call` / `.call_direct` / `.tail_call` arm (the caller
// has already written `callee(`; this writes the args and NO trailing `)`).
fn emitCallArgs(emitter: *C89Emitter, args_start: u32, args_count: u32) void {
    var ai: u32 = @intCast(u32, 0);
    while (ai < args_count) : (ai += @intCast(u32, 1)) {
        if (ai > @intCast(u32, 0)) {
            var eca_sc: []const u8 = ", ";
            bufferedWriterWrite(&emitter.writer, eca_sc);
        }
        emitValueExpr(emitter, args_start + ai, @intCast(u32, 0));
    }
}

fn bfByteRefWrite(writer: *BufferedWriter, base_c: []const u8, is_ptr: u8, byte_idx: u32) void {
    bufferedWriterWrite(writer, base_c);
    if (is_ptr != @intCast(u8, 0)) {
        var arrow: []const u8 = "->_[";
        bufferedWriterWrite(writer, arrow);
    } else {
        var dot: []const u8 = "._[";
        bufferedWriterWrite(writer, dot);
    }
    bfWriteU32(writer, byte_idx);
    var close: []const u8 = "]";
    bufferedWriterWrite(writer, close);
}

fn emitterTempIsPackedStructPtr(emitter: *C89Emitter, temp_id: u32) u8 {
    var tid = getTempTypeByIndex(emitter, temp_id);
    if (tid == @intCast(u32, 0xFFFFFFFF)) return @intCast(u8, 0);
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    if (ty.kind == type_mod.TypeKind.ptr_type or ty.kind == type_mod.TypeKind.many_ptr_type) return @intCast(u8, 1);
    return @intCast(u8, 0);
}

fn emitPackedStoreBitfield(emitter: *C89Emitter, base_c: []const u8, is_ptr: u8, bit_offset: u32, bit_width: u32, val_c: []const u8) void {
    var lo: u32 = bit_offset % @intCast(u32, 8);
    var b_first: u32 = bit_offset / @intCast(u32, 8);
    var b_last: u32 = (bit_offset + bit_width - @intCast(u32, 1)) / @intCast(u32, 8);
    var nbytes: u32 = b_last - b_first + @intCast(u32, 1);
    var k: u32 = @intCast(u32, 0);
    while (k < nbytes) : (k += @intCast(u32, 1)) {
        var byte: u32 = b_first + k;
        var inbyte_lo: u32 = @intCast(u32, 0);
        var count: u32 = @intCast(u32, 0);
        var vs: u32 = @intCast(u32, 0);
        if (k == @intCast(u32, 0)) {
            inbyte_lo = lo;
            count = @intCast(u32, 8) - lo;
            if (bit_width < count) count = bit_width;
            vs = @intCast(u32, 0);
        } else {
            inbyte_lo = @intCast(u32, 0);
            vs = k * @intCast(u32, 8) - lo;
            if (byte == b_last) {
                count = (bit_offset + bit_width) - byte * @intCast(u32, 8);
            } else {
                count = @intCast(u32, 8);
            }
        }
        var win_mask: u32 = @intCast(u32, 0);
        var sh: u32 = @intCast(u32, 0);
        while (sh < count) : (sh += @intCast(u32, 1)) { win_mask = (win_mask << @intCast(u32, 1)) | @intCast(u32, 1); }
        var clear_val: u32 = ~(win_mask << inbyte_lo) & @intCast(u32, 0xFF);
        bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
        bfByteRefWrite(&emitter.writer, base_c, is_ptr, byte);
        var eq: []const u8 = " = (unsigned char)(((unsigned int)";
        bufferedWriterWrite(&emitter.writer, eq);
        bfByteRefWrite(&emitter.writer, base_c, is_ptr, byte);
        var and1: []const u8 = " & ";
        bufferedWriterWrite(&emitter.writer, and1);
        bfWriteU32(&emitter.writer, clear_val);
        var or1: []const u8 = ") | (((unsigned int)";
        bufferedWriterWrite(&emitter.writer, or1);
        bufferedWriterWrite(&emitter.writer, val_c);
        var shr: []const u8 = " >> ";
        bufferedWriterWrite(&emitter.writer, shr);
        bfWriteU32(&emitter.writer, vs);
        var and2: []const u8 = ") & ";
        bufferedWriterWrite(&emitter.writer, and2);
        bfWriteU32(&emitter.writer, win_mask);
        var shl: []const u8 = ") << ";
        bufferedWriterWrite(&emitter.writer, shl);
        bfWriteU32(&emitter.writer, inbyte_lo);
        var end1: []const u8 = ");\n";
        bufferedWriterWrite(&emitter.writer, end1);
    }
}

fn emitPackedLoadBitfield(emitter: *C89Emitter, result_c: []const u8, base_c: []const u8, is_ptr: u8, bit_offset: u32, bit_width: u32, is_signed: u8) void {
    var lo: u32 = bit_offset % @intCast(u32, 8);
    var b_first: u32 = bit_offset / @intCast(u32, 8);
    var b_last: u32 = (bit_offset + bit_width - @intCast(u32, 1)) / @intCast(u32, 8);
    var mask_w: u32 = @intCast(u32, 0);
    var shw: u32 = @intCast(u32, 0);
    while (shw < bit_width) : (shw += @intCast(u32, 1)) { if (shw >= @intCast(u32, 31)) break; mask_w = (mask_w << @intCast(u32, 1)) | @intCast(u32, 1); }
    var sbit: u32 = @intCast(u32, 1) << (bit_width - @intCast(u32, 1));
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    if (is_signed != @intCast(u8, 0) and bit_width < @intCast(u32, 32)) {
        var blk0: []const u8 = "{ unsigned int zT_pkread = (unsigned int)(( ";
        bufferedWriterWrite(&emitter.writer, blk0);
    } else {
        bufferedWriterWrite(&emitter.writer, result_c);
        var plain0: []const u8 = " = (unsigned int)(( ";
        bufferedWriterWrite(&emitter.writer, plain0);
    }
    var k: u32 = @intCast(u32, 0);
    while (k < b_last - b_first + @intCast(u32, 1)) : (k += @intCast(u32, 1)) {
        var byte: u32 = b_first + k;
        if (k != @intCast(u32, 0)) {
            var or2: []const u8 = "| ";
            bufferedWriterWrite(&emitter.writer, or2);
        }
        var open2: []const u8 = "((unsigned int)";
        bufferedWriterWrite(&emitter.writer, open2);
        bfByteRefWrite(&emitter.writer, base_c, is_ptr, byte);
        if (k == @intCast(u32, 0)) {
            var shr2: []const u8 = " >> ";
            bufferedWriterWrite(&emitter.writer, shr2);
            bfWriteU32(&emitter.writer, lo);
        } else {
            var shl2: []const u8 = " << ";
            bufferedWriterWrite(&emitter.writer, shl2);
            bfWriteU32(&emitter.writer, k * @intCast(u32, 8) - lo);
        }
        var close2: []const u8 = ") ";
        bufferedWriterWrite(&emitter.writer, close2);
    }
    if (is_signed != @intCast(u8, 0) and bit_width < @intCast(u32, 32)) {
        var sx0: []const u8 = "& ";
        bufferedWriterWrite(&emitter.writer, sx0);
        bfWriteU32(&emitter.writer, mask_w);
        var sx1: []const u8 = ")); ";
        bufferedWriterWrite(&emitter.writer, sx1);
        bufferedWriterWrite(&emitter.writer, result_c);
        var sx2: []const u8 = " = (int)((zT_pkread ^ ";
        bufferedWriterWrite(&emitter.writer, sx2);
        bfWriteU32(&emitter.writer, sbit);
        var sx3: []const u8 = ") - ";
        bufferedWriterWrite(&emitter.writer, sx3);
        bfWriteU32(&emitter.writer, sbit);
        var sx4: []const u8 = "); }\n";
        bufferedWriterWrite(&emitter.writer, sx4);
    } else {
        if (bit_width < @intCast(u32, 32)) {
            var us0: []const u8 = "& ";
            bufferedWriterWrite(&emitter.writer, us0);
            bfWriteU32(&emitter.writer, mask_w);
        }
        var end2: []const u8 = "));\n";
        bufferedWriterWrite(&emitter.writer, end2);
    }
}

// A15 `-fsafe` integer-overflow op mapping. The overflow/UB-free math lives in
// the runtime helpers (`zig_wrap_*` / `zig_overflow_flag_*`, mirrored in
// zig_runtime.h); the emitter only maps each op to the helper call selected by
// the lowering-computed `is_signed`/`width` fields. NO MIN/MAX/signedness/
// short-circuit logic here.
fn emitCastToC(emitter: *C89Emitter, cname: []const u8, temp_id: u32) void {
    var o1: []const u8 = "((";
    bufferedWriterWrite(&emitter.writer, o1);
    bufferedWriterWrite(&emitter.writer, cname);
    var o2: []const u8 = ")(";
    bufferedWriterWrite(&emitter.writer, o2);
    emitValueExpr(emitter, temp_id, @intCast(u32, 0));
    var c: []const u8 = "))";
    bufferedWriterWrite(&emitter.writer, c);
}

fn emitUintLiteral(emitter: *C89Emitter, v: u32) void {
    var b: [12]u8 = undefined;
    var l = itoa_mod.itoa(v, b[0..]);
    var start: usize = @intCast(usize, 11) - @intCast(usize, l);
    var end: usize = @intCast(usize, 11);
    bufferedWriterWrite(&emitter.writer, b[start..end]);
}

// result = zig_wrap_<add|sub|mul|shl>_<s|u>((T)lhs, (T)rhs, <w>u);
fn emitWrapOp(emitter: *C89Emitter, kind: u8, lhs: u32, rhs: u32, result: u32, w: u8, s: u8) void {
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, resolveTempName(emitter, result));
    var eq: []const u8 = " = ";
    bufferedWriterWrite(&emitter.writer, eq);
    var h: []const u8 = "";
    if (kind == lir_mod.CHECK_OP_ADD) {
        if (s != @intCast(u8, 0)) { h = "zig_wrap_add_s"; } else { h = "zig_wrap_add_u"; }
    } else if (kind == lir_mod.CHECK_OP_SUB) {
        if (s != @intCast(u8, 0)) { h = "zig_wrap_sub_s"; } else { h = "zig_wrap_sub_u"; }
    } else if (kind == lir_mod.CHECK_OP_MUL) {
        if (s != @intCast(u8, 0)) { h = "zig_wrap_mul_s"; } else { h = "zig_wrap_mul_u"; }
    } else {
        if (s != @intCast(u8, 0)) { h = "zig_wrap_shl_s"; } else { h = "zig_wrap_shl_u"; }
    }
    bufferedWriterWrite(&emitter.writer, h);
    var lp: []const u8 = "(";
    bufferedWriterWrite(&emitter.writer, lp);
    if (s != @intCast(u8, 0)) { emitCastToC(emitter, "z64", lhs); } else { emitCastToC(emitter, "zu64", lhs); }
    var cm: []const u8 = ", ";
    bufferedWriterWrite(&emitter.writer, cm);
    if (s != @intCast(u8, 0)) { emitCastToC(emitter, "z64", rhs); } else { emitCastToC(emitter, "zu64", rhs); }
    bufferedWriterWrite(&emitter.writer, cm);
    emitUintLiteral(emitter, @intCast(u32, w));
    var tr: []const u8 = "u);\n";
    bufferedWriterWrite(&emitter.writer, tr);
}

// result = zig_wrap_neg_<s|u>((T)value, <w>u);
fn emitWrapNeg(emitter: *C89Emitter, value: u32, result: u32, w: u8, s: u8) void {
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, resolveTempName(emitter, result));
    var eq: []const u8 = " = ";
    bufferedWriterWrite(&emitter.writer, eq);
    if (s != @intCast(u8, 0)) { var h: []const u8 = "zig_wrap_neg_s"; bufferedWriterWrite(&emitter.writer, h); } else { var h: []const u8 = "zig_wrap_neg_u"; bufferedWriterWrite(&emitter.writer, h); }
    var lp: []const u8 = "(";
    bufferedWriterWrite(&emitter.writer, lp);
    if (s != @intCast(u8, 0)) { emitCastToC(emitter, "z64", value); } else { emitCastToC(emitter, "zu64", value); }
    var cm: []const u8 = ", ";
    bufferedWriterWrite(&emitter.writer, cm);
    emitUintLiteral(emitter, @intCast(u32, w));
    var tr: []const u8 = "u);\n";
    bufferedWriterWrite(&emitter.writer, tr);
}

// result = zig_overflow_flag_<op>_<s|u>((T)lhs, (T)rhs, <w>u); (rhs ignored for NEG)
fn emitFlagOp(emitter: *C89Emitter, op: u8, lhs: u32, rhs: u32, result: u32, w: u8, s: u8) void {
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, resolveTempName(emitter, result));
    var eq: []const u8 = " = ";
    bufferedWriterWrite(&emitter.writer, eq);
    var h: []const u8 = "";
    if (op == lir_mod.CHECK_OP_ADD) {
        if (s != @intCast(u8, 0)) { h = "zig_overflow_flag_add_s"; } else { h = "zig_overflow_flag_add_u"; }
    } else if (op == lir_mod.CHECK_OP_SUB) {
        if (s != @intCast(u8, 0)) { h = "zig_overflow_flag_sub_s"; } else { h = "zig_overflow_flag_sub_u"; }
    } else if (op == lir_mod.CHECK_OP_MUL) {
        if (s != @intCast(u8, 0)) { h = "zig_overflow_flag_mul_s"; } else { h = "zig_overflow_flag_mul_u"; }
    } else if (op == lir_mod.CHECK_OP_SHL) {
        if (s != @intCast(u8, 0)) { h = "zig_overflow_flag_shl_s"; } else { h = "zig_overflow_flag_shl_u"; }
    } else {
        if (s != @intCast(u8, 0)) { h = "zig_overflow_flag_neg_s"; } else { h = "zig_overflow_flag_neg_u"; }
    }
    bufferedWriterWrite(&emitter.writer, h);
    var lp: []const u8 = "(";
    bufferedWriterWrite(&emitter.writer, lp);
    if (s != @intCast(u8, 0)) { emitCastToC(emitter, "z64", lhs); } else { emitCastToC(emitter, "zu64", lhs); }
    if (op != lir_mod.CHECK_OP_NEG) {
        var cm: []const u8 = ", ";
        bufferedWriterWrite(&emitter.writer, cm);
        if (s != @intCast(u8, 0)) { emitCastToC(emitter, "z64", rhs); } else { emitCastToC(emitter, "zu64", rhs); }
    }
    var cm2: []const u8 = ", ";
    bufferedWriterWrite(&emitter.writer, cm2);
    emitUintLiteral(emitter, @intCast(u32, w));
    var tr: []const u8 = "u);\n";
    bufferedWriterWrite(&emitter.writer, tr);
}



 fn emitInst(emitter: *C89Emitter, inst: LirInst, inst_bb: usize, inst_ii: usize) void {
    var ins: []const u8 = "I\n"; pal.markerWrite(ins);
    switch (inst) {
        .nop => {},
        .trap => {
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var trp: []const u8 = "pal_trap();\n";
            bufferedWriterWrite(&emitter.writer, trp);
        },
        .add_with_overflow => |o| { emitWrapOp(emitter, lir_mod.CHECK_OP_ADD, o.lhs, o.rhs, o.result, o.width, o.is_signed); },
        .sub_with_overflow => |o| { emitWrapOp(emitter, lir_mod.CHECK_OP_SUB, o.lhs, o.rhs, o.result, o.width, o.is_signed); },
        .mul_with_overflow => |o| { emitWrapOp(emitter, lir_mod.CHECK_OP_MUL, o.lhs, o.rhs, o.result, o.width, o.is_signed); },
        .shl_with_overflow => |o| { emitWrapOp(emitter, lir_mod.CHECK_OP_SHL, o.lhs, o.rhs, o.result, o.width, o.is_signed); },
        .neg_with_overflow => |o| { emitWrapNeg(emitter, o.value, o.result, o.width, o.is_signed); },
        .overflow_flag => |o| { emitFlagOp(emitter, o.op, o.lhs, o.rhs, o.result, o.width, o.is_signed); },
        .check_trap => |ct| {
            var ct_c = resolveTempName(emitter, ct.cond);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var ct_o: []const u8 = "if (!(";
            bufferedWriterWrite(&emitter.writer, ct_o);
            bufferedWriterWrite(&emitter.writer, ct_c);
            var ct_c2: []const u8 = ")) { pal_trap(); }\n";
            bufferedWriterWrite(&emitter.writer, ct_c2);
        },
        .ret_void => {
            var rv_rt = emitter.current_fn.return_type;
            if (hiddenResultEligible(emitter, rv_rt, emitter.current_fn.is_extern, emitter.current_fn.is_export)) {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var s0: []const u8 = "{ ";
                bufferedWriterWrite(&emitter.writer, s0);
                var rv_cn = getCTypeName(emitter.registry, emitter.mangler, rv_rt);
                bufferedWriterWrite(&emitter.writer, rv_cn);
                var s1: []const u8 = " zT_ret_void = {0};\n";
                bufferedWriterWrite(&emitter.writer, s1);
                emitArrayValueCopy(emitter, rv_rt, "(*Z98_array_result)", "zT_ret_void", .stored);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var s2: []const u8 = "return;\n";
                bufferedWriterWrite(&emitter.writer, s2);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var s3: []const u8 = "}\n";
                bufferedWriterWrite(&emitter.writer, s3);
            } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                if (rv_rt == type_mod.TYPE_VOID or rv_rt == type_mod.TYPE_UNDEFINED or rv_rt == @intCast(u32, 0)) {
                    var s: []const u8 = "return;\n";
                    bufferedWriterWrite(&emitter.writer, s);
                } else if (type_mod.typeRegistryIsScalarC(emitter.registry, rv_rt) == @intCast(u8, 1)) {
                    var s: []const u8 = "return 0;\n";
                    bufferedWriterWrite(&emitter.writer, s);
                } else {
                    var s0: []const u8 = "{ ";
                    bufferedWriterWrite(&emitter.writer, s0);
                    var rv_cn = getCTypeName(emitter.registry, emitter.mangler, rv_rt);
                    bufferedWriterWrite(&emitter.writer, rv_cn);
                    var s1: []const u8 = " zT_ret_void = {0}; return zT_ret_void; }\n";
                    bufferedWriterWrite(&emitter.writer, s1);
                }
            }
        },
        .loop_header => |hdr| {
            if (emitter.bb_used_count > @intCast(u32, 0) and emitter.bb_used[@intCast(usize, 0)] != @intCast(u8, 0)) {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var label_s: []const u8 = "z_bb_0:\n";
                bufferedWriterWrite(&emitter.writer, label_s);
            }
        },
        .label => {},

         .decl_local => |dl| {},
            .assign => |a| {
             var asx_m: []const u8 = "ASX:d"; pal.markerWrite(asx_m);
             var asx_db: [10]u8 = undefined; var asx_dl = itoa_mod.itoa(a.dst, asx_db[0..]); var asx_ds: usize = @intCast(usize, 9) - @intCast(usize, asx_dl); pal.markerWrite(asx_db[asx_ds..@intCast(usize, 9)]);
             var asx_sb: [10]u8 = undefined; var asx_sl = itoa_mod.itoa(a.src, asx_sb[0..]); var asx_ss: usize = @intCast(usize, 9) - @intCast(usize, asx_sl); pal.markerWrite(asx_sb[asx_ss..@intCast(usize, 9)]);
             var asx_nl: []const u8 = "\n"; pal.markerWrite(asx_nl);
             var as_tj: usize = @intCast(usize, 0);
             while (as_tj < emitter.current_fn.hoisted_temps.len) : (as_tj += @intCast(usize, 1)) {
                 var as_ht = emitter.current_fn.hoisted_temps.items[as_tj];
                 if (as_ht.temp_id == a.dst) {
                     var as_m: []const u8 = "AS:t";
                     pal.markerWriteInt(as_m, as_ht.type_id);
                     break;
                 }
             }
             if (pal.isMarkersEnabled()) {
             var mkb: []const u8 = "/*==MARKER_ASSIGN dst=";
            bufferedWriterWrite(&emitter.writer, mkb);
            var mkdst = resolveTempName(emitter, a.dst);
            bufferedWriterWrite(&emitter.writer, mkdst);
            var mksep: []const u8 = " src=";
            bufferedWriterWrite(&emitter.writer, mksep);
            var mksrc = resolveTempName(emitter, a.src);
            bufferedWriterWrite(&emitter.writer, mksrc);
            var mkend: []const u8 = "==*/\n";
            bufferedWriterWrite(&emitter.writer, mkend);
            }
            var dst = if (a.name_id != @intCast(u32, 0)) nm_mod.nameManglerMintLocal(emitter.mangler, a.name_id, emitter.current_fn_scope) else resolveTempName(emitter, a.dst);
            var src = resolveTempName(emitter, a.src);
            var rfli: u32 = emitter.fl_count;
            while (rfli > @intCast(u32, 0)) { rfli = rfli - @intCast(u32, 1); if (emitter.fl_temps[@intCast(usize, rfli)] == a.dst) { dst = nm_mod.nameManglerMintLocal(emitter.mangler, emitter.fl_name_ids[@intCast(usize, rfli)], emitter.current_fn_scope); break; } }
            var as_dname: u32 = @intCast(u32, 0);
            if (a.name_id != @intCast(u32, 0)) { as_dname = a.name_id; }
            else if (rfli < emitter.fl_count and emitter.fl_temps[@intCast(usize, rfli)] == a.dst) { as_dname = emitter.fl_name_ids[@intCast(usize, rfli)]; }
            if (as_dname != @intCast(u32, 0) and isDeadLocalName(emitter, as_dname) != @intCast(u8, 0)) {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var vd: []const u8 = "(void)";
                bufferedWriterWrite(&emitter.writer, vd);
                bufferedWriterWrite(&emitter.writer, src);
                var vd2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, vd2);
                return;
            }
            var a_dst_ty = hoistedTypeOf(emitter, a.dst);
            var dty = emitter.registry.types_items[@intCast(usize, a_dst_ty)];
            if (dty.kind == type_mod.TypeKind.array_type) {
                var a_copy_form = arraySourceFormForTemp(emitter, a_dst_ty, a.src);
                emitArrayValueCopy(emitter, a_dst_ty, dst, src, a_copy_form);
            } else {

                var as_cast: []const u8 = "";
                var as_dty: u32 = @intCast(u32, 0xFFFFFFFF);
                var as_dsg: u8 = @intCast(u8, 0);
                if (getTempEffType(emitter, a.dst, &as_dty, &as_dsg) == @intCast(u8, 1) and type_mod.typeRegistryIsPointer(emitter.registry, as_dty)) {
                    var as_sty: u32 = @intCast(u32, 0xFFFFFFFF);
                    var as_ssg: u8 = @intCast(u8, 0);
                    if (getTempEffType(emitter, a.src, &as_sty, &as_ssg) == @intCast(u8, 1) and type_mod.typeRegistryIsIntKind(emitter.registry, as_sty) != @intCast(u8, 0)) {
                        as_cast = getCTypeName(emitter.registry, emitter.mangler, as_dty);
                    }
                }
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var sep: []const u8 = " = ";
                bufferedWriterWrite(&emitter.writer, sep);
                if (as_cast.len != @intCast(usize, 0)) {
                    var ac0: []const u8 = "("; bufferedWriterWrite(&emitter.writer, ac0);
                    bufferedWriterWrite(&emitter.writer, as_cast);
                    var ac1: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, ac1);
                }
                bufferedWriterWrite(&emitter.writer, src);
                var sep2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, sep2);
            }
        },
          .assign_field => |a| {
              var base: []const u8 = if (a.name_id != @intCast(u32, 0)) nm_mod.nameManglerMintLocal(emitter.mangler, a.name_id, emitter.current_fn_scope) else resolveTempName(emitter, a.base);
              var src = resolveTempName(emitter, a.src);
              bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
              if (dceFieldIsArray(emitter.registry, a.field_type_id)) {
                  var vp: []const u8 = "(void)";
                  bufferedWriterWrite(&emitter.writer, vp);
              }
              emitFieldAssign(&emitter.writer, emitter.indent, emitter.registry, emitter.mangler, emitter.interner, emitter.current_fn, emitter.current_fn.hoisted_temps.items, emitter.current_fn.hoisted_temps.len, base, a.base, a.field_id, src, a.src, a.field_name_id, a.field_type_id, emitter);
              var afe_m: []const u8 = "AFE:b"; pal.markerWrite(afe_m);
              var afe_bb: [10]u8 = undefined; var afe_bl = itoa_mod.itoa(a.base, afe_bb[0..]); var afe_bs: usize = @intCast(usize, 9) - @intCast(usize, afe_bl); pal.markerWrite(afe_bb[afe_bs..@intCast(usize, 9)]);
              var afe_fm: []const u8 = "f"; pal.markerWriteInt(afe_fm, a.field_id);
          },
          .assign_index => |a| {
            var adm2: []const u8 = "AIDX:b"; pal.markerWrite(adm2);
            var adm2b: [10]u8 = undefined; var adm2l = itoa_mod.itoa(a.base, adm2b[0..]); var adm2s: usize = @intCast(usize, 9) - @intCast(usize, adm2l); pal.markerWrite(adm2b[adm2s..@intCast(usize, 9)]);
            var adm2i: []const u8 = "i"; pal.markerWrite(adm2i);
            var adm2ib: [10]u8 = undefined; var adm2il = itoa_mod.itoa(a.index, adm2ib[0..]); var adm2is: usize = @intCast(usize, 9) - @intCast(usize, adm2il); pal.markerWrite(adm2ib[adm2is..@intCast(usize, 9)]);
            var adm2s2: []const u8 = "s"; pal.markerWrite(adm2s2);
            var adm2sb: [10]u8 = undefined; var adm2sl = itoa_mod.itoa(a.src, adm2sb[0..]); var adm2ss: usize = @intCast(usize, 9) - @intCast(usize, adm2sl); pal.markerWrite(adm2sb[adm2ss..@intCast(usize, 9)]);
            var adm2nl2: []const u8 = " "; pal.markerWrite(adm2nl2);
            var base: []const u8 = if (a.name_id != @intCast(u32, 0)) nm_mod.nameManglerMintLocal(emitter.mangler, a.name_id, emitter.current_fn_scope) else resolveTempName(emitter, a.base);
            var idx = resolveTempName(emitter, a.index);
            var src = resolveTempName(emitter, a.src);
            var src_name = resolveTempName(emitter, a.src);

            {
                // Task 2g-F/F10: storing an array VALUE into an indexed element
                // (`base[idx] = src;`) is an illegal array-to-array C
                // assignment. Resolve the destination element type and
                // designator once, then force the shared byte copy with `_i`.
                // A non-array element keeps the legacy `emitBaseIdxAccess` path.
                var ai_dst_tid: u32 = @intCast(u32, 0xFFFFFFFF);
                var ai_base_ty = hoistedTypeOf(emitter, a.base);
                if (ai_base_ty != @intCast(u32, 0) and @intCast(usize, ai_base_ty) < emitter.registry.types_len) {
                    var ai_bty = emitter.registry.types_items[@intCast(usize, ai_base_ty)];
                    if (ai_bty.kind == type_mod.TypeKind.array_type) {
                        var ai_bap = emitter.registry.array_items[@intCast(usize, ai_bty.payload_idx)];
                        ai_dst_tid = ai_bap.elem;
                    } else if (ai_bty.kind == type_mod.TypeKind.ptr_type or ai_bty.kind == type_mod.TypeKind.many_ptr_type) {
                        var ai_pbase = emitter.registry.ptr_items[@intCast(usize, ai_bty.payload_idx)].base;
                        if (typeIsPlainArray(emitter.registry, ai_pbase)) {
                            var ai_pap = emitter.registry.array_items[@intCast(usize, emitter.registry.types_items[@intCast(usize, ai_pbase)].payload_idx)];
                            ai_dst_tid = ai_pap.elem;
                        }
                    }
                }
                if (!typeIsPlainArray(emitter.registry, ai_dst_tid)) {
                    emitBaseIdxAccess(emitter, a.base, a.index, src_name, @intCast(u8, 1), @intCast(u8, 0), @intCast(u32, 0));
                } else {
                    var ai_not_msg: []const u8 = "internal: array index source is not an array value";
                    var ai_mm_msg: []const u8 = "internal: array index source/destination shape mismatch";
                    var ai_form_msg: []const u8 = "internal: invalid array index source form";
                    var ai_is_ptr_arr = isBasePtrToArray(emitter, a.base);
                    var ai_dst: BufferedWriter = bufferedWriterInitFd(@intCast(usize, 0xFFFFFFFF));
                    ai_dst.pos = @intCast(usize, 0);
                    if (ai_is_ptr_arr != @intCast(u8, 0)) {
                        var ai_op: []const u8 = "(*"; bufferedWriterWrite(&ai_dst, ai_op);
                    }
                    bufferedWriterWrite(&ai_dst, base);
                    if (ai_is_ptr_arr != @intCast(u8, 0)) {
                        var ai_cp: []const u8 = ")"; bufferedWriterWrite(&ai_dst, ai_cp);
                    }
                    var ai_lb: []const u8 = "["; bufferedWriterWrite(&ai_dst, ai_lb);
                    bufferedWriterWrite(&ai_dst, idx);
                    var ai_rb: []const u8 = "]"; bufferedWriterWrite(&ai_dst, ai_rb);
                    emitArrayDesignatorStore(emitter, ai_dst.buf[0..ai_dst.pos], ai_dst_tid, src, a.src, "_i", false, ai_not_msg, ai_mm_msg, ai_form_msg);
                }
            }
        },
        .jump => |bb| {
            var jxp_m: []const u8 = "JXP\n"; pal.markerWrite(jxp_m);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var s: []const u8 = "goto z_bb_";
            bufferedWriterWrite(&emitter.writer, s);
            var nb: [16]u8 = undefined;
            var nl = itoa_mod.itoa(bb, nb[0..]);
            var ns: u32 = @intCast(u32, @intCast(u32, 15) - nl);
            var si: usize = @intCast(usize, ns);
            var ei: usize = @intCast(usize, 15);
            bufferedWriterWrite(&emitter.writer, nb[si..ei]);
            var s2: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, s2);
        },
        .branch => |b| {
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var s: []const u8 = "if (";
            bufferedWriterWrite(&emitter.writer, s);
            emitValueExpr(emitter, b.cond, @intCast(u32, 0));
            var s2: []const u8 = ") goto z_bb_";
            bufferedWriterWrite(&emitter.writer, s2);
            var tb: [16]u8 = undefined;
            var tl: u32 = itoa_mod.itoa(b.then_bb, tb[0..]);
            var ts: u32 = @intCast(u32, @intCast(u32, 15) - tl);
            var tsi: usize = @intCast(usize, ts);
            var tei: usize = @intCast(usize, 15);
            bufferedWriterWrite(&emitter.writer, tb[tsi..tei]);
            var s3: []const u8 = "; else goto z_bb_";
            bufferedWriterWrite(&emitter.writer, s3);
            var eb: [16]u8 = undefined;
            var el: u32 = itoa_mod.itoa(b.else_bb, eb[0..]);
            var es: u32 = @intCast(u32, @intCast(u32, 15) - el);
            var esi: usize = @intCast(usize, es);
            var eei: usize = @intCast(usize, 15);
            bufferedWriterWrite(&emitter.writer, eb[esi..eei]);
            var s4: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, s4);
        },
        .ret => |v| {
            if (hiddenResultEligible(emitter, emitter.current_fn.return_type, emitter.current_fn.is_extern, emitter.current_fn.is_export)) {
                var rv = resolveTempName(emitter, v);
                var rv_copy_form = arraySourceFormForTemp(emitter, emitter.current_fn.return_type, v);
                emitArrayValueCopy(emitter, emitter.current_fn.return_type, "(*Z98_array_result)", rv, rv_copy_form);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var s: []const u8 = "return;\n";
                bufferedWriterWrite(&emitter.writer, s);
            } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var s: []const u8 = "return ";
                bufferedWriterWrite(&emitter.writer, s);
                emitValueExpr(emitter, v, @intCast(u32, 0));
                var s2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, s2);
            }
        },
        .load_local => |ll| {
            var result = resolveTempName(emitter, ll.result);
            var name = nm_mod.nameManglerMintLocal(emitter.mangler, ll.name_id, emitter.current_fn_scope);
            var llm: []const u8 = "LL:n"; pal.markerWrite(llm);
            var llnb: [10]u8 = undefined; var llnl = itoa_mod.itoa(ll.name_id, llnb[0..]); var llns: usize = @intCast(usize, 9) - @intCast(usize, llnl); pal.markerWrite(llnb[llns..@intCast(usize, 9)]);
            var llrm: []const u8 = "r"; pal.markerWriteInt(llrm, ll.result);
            var ll_is_arr: u8 = @intCast(u8, 0);
            var ll_res_ty = hoistedTypeOf(emitter, ll.result);
            var ll_dty = emitter.registry.types_items[@intCast(usize, ll_res_ty)];
            if (ll_dty.kind == type_mod.TypeKind.array_type) {
                ll_is_arr = @intCast(u8, 1);
            }
            if (ll_is_arr == @intCast(u8, 1)) {
                emitArrayValueCopy(emitter, ll_res_ty, result, name, .stored);
            } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, result);
                var s: []const u8 = " = ";
                bufferedWriterWrite(&emitter.writer, s);
                bufferedWriterWrite(&emitter.writer, name);
                var s2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, s2);
            }
        },
         .store_local => |sl| {
              var stl_m: []const u8 = "STL:n"; pal.markerWrite(stl_m);
              var stl_nb: [10]u8 = undefined; var stl_nl = itoa_mod.itoa(sl.name_id, stl_nb[0..]); var stl_ns: usize = @intCast(usize, 9) - @intCast(usize, stl_nl); pal.markerWrite(stl_nb[stl_ns..@intCast(usize, 9)]);
              var stl_vm: []const u8 = "v"; pal.markerWriteInt(stl_vm, sl.value);
             var val = resolveTempName(emitter, sl.value);
            var name = nm_mod.nameManglerMintLocal(emitter.mangler, sl.name_id, emitter.current_fn_scope);
            var stln_m: []const u8 = "STN:"; pal.markerWrite(stln_m);
            pal.markerWrite(name);
            var stln_c: []const u8 = "="; pal.markerWrite(stln_c);
            pal.markerWrite(val);
            var stln_nl: []const u8 = "\n"; pal.markerWrite(stln_nl);
            if ((name.len == @intCast(usize, 1) and name[0] == '_') or isDeadLocalName(emitter, sl.name_id) != @intCast(u8, 0)) {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var vd: []const u8 = "(void)";
                bufferedWriterWrite(&emitter.writer, vd);
                emitValueExpr(emitter, sl.value, @intCast(u32, 0));
                var vd2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, vd2);
            } else {
                var sl_shape = arrayValueShapeOfTemp(emitter, sl.value);
                if (sl_shape != @intCast(u32, 0)) {
                    var sl_form: ArrayCopySourceForm = .invalid;
                    var sl_pre = resolveArrayCopyForm(emitter, sl_shape, sl.value, &sl_form);
                    if (sl_pre != .ok) {
                        var sl_msg: []const u8 = "internal: invalid array local-store source form";
                        emitArrayCopyIce(emitter, sl_msg);
                        return;
                    }
                    emitArrayValueCopy(emitter, sl_shape, name, val, sl_form);
                } else {
                    var stl_cast: []const u8 = "";
                    var stl_ltid: u32 = @intCast(u32, 0xFFFFFFFF);
                    var stl_fi: u32 = emitter.fl_count;
                    while (stl_fi > @intCast(u32, 0)) {
                        stl_fi = stl_fi - @intCast(u32, 1);
                        if (emitter.fl_name_ids[@intCast(usize, stl_fi)] == sl.name_id) {
                            stl_ltid = emitter.fl_temps[@intCast(usize, stl_fi)];
                            break;
                        }
                    }
                    if (stl_ltid != @intCast(u32, 0xFFFFFFFF)) {
                        var stl_ty: u32 = @intCast(u32, 0xFFFFFFFF);
                        var stl_sg: u8 = @intCast(u8, 0);
                        if (getTempEffType(emitter, stl_ltid, &stl_ty, &stl_sg) == @intCast(u8, 1) and type_mod.typeRegistryIsPointer(emitter.registry, stl_ty)) {
                            var stl_vty: u32 = @intCast(u32, 0xFFFFFFFF);
                            var stl_vsg: u8 = @intCast(u8, 0);
                            if (getTempEffType(emitter, sl.value, &stl_vty, &stl_vsg) == @intCast(u8, 1) and type_mod.typeRegistryIsIntKind(emitter.registry, stl_vty) != @intCast(u8, 0)) {
                                stl_cast = getCTypeName(emitter.registry, emitter.mangler, stl_ty);
                            }
                        }
                    }
                    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                    bufferedWriterWrite(&emitter.writer, name);
                    var s: []const u8 = " = ";
                    bufferedWriterWrite(&emitter.writer, s);
                    if (stl_cast.len != @intCast(usize, 0)) {
                        var stl_c0: []const u8 = "(";
                        bufferedWriterWrite(&emitter.writer, stl_c0);
                        bufferedWriterWrite(&emitter.writer, stl_cast);
                        var stl_c1: []const u8 = ")";
                        bufferedWriterWrite(&emitter.writer, stl_c1);
                    }
                    emitValueExpr(emitter, sl.value, @intCast(u32, 0));
                    var s2: []const u8 = ";\n";
                    bufferedWriterWrite(&emitter.writer, s2);
                }
            }
        },
        .load_global => |lg| {
            var lg_tid = hoistedTypeId(emitter, lg.result);
            var gmid = nm_mod.nameManglerMangleGlobal(emitter.mangler, emitter.registry, lg.name_id, lg.module_id, lg_tid);
            hash_mod.u32ToU32MapPut(&emitter.temp_global_map, lg.result, gmid);
        },
        .store_global => |sg| {
            var sg_tid = hoistedTypeId(emitter, sg.value);
            var sg_shape = arrayValueShapeOfTemp(emitter, sg.value);
            var sg_mangle_tid: u32 = if (sg_shape != @intCast(u32, 0)) sg_shape else sg_tid;
            var val = resolveTempName(emitter, sg.value);
            var sgmid = nm_mod.nameManglerMangleGlobal(emitter.mangler, emitter.registry, sg.name_id, sg.module_id, sg_mangle_tid);
            var name = interner_mod.stringInternerGet(emitter.interner, sgmid);
            if (sg_shape != @intCast(u32, 0)) {
                var sg_form: ArrayCopySourceForm = .invalid;
                var sg_pre = resolveArrayCopyForm(emitter, sg_shape, sg.value, &sg_form);
                if (sg_pre != .ok) {
                    var sg_msg: []const u8 = "internal: invalid array global-store source form";
                    emitArrayCopyIce(emitter, sg_msg);
                    return;
                }
                emitArrayValueCopy(emitter, sg_shape, name, val, sg_form);
            } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, name);
                var s: []const u8 = " = ";
                bufferedWriterWrite(&emitter.writer, s);
                emitValueExpr(emitter, sg.value, @intCast(u32, 0));
                var s2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, s2);
            }
        },
           .load_field => |lf| {
               var base = if (lf.name_id != @intCast(u32, 0) and lf.name_id != @intCast(u32, 0xFFFFFFFF)) nm_mod.nameManglerMintLocal(emitter.mangler, lf.name_id, emitter.current_fn_scope) else resolveTempName(emitter, lf.base);
               var result = resolveTempName(emitter, lf.result);
               var lfd_m: []const u8 = "LFD:b"; pal.markerWrite(lfd_m);
               var lfd_bb: [10]u8 = undefined; var lfd_bl = itoa_mod.itoa(lf.base, lfd_bb[0..]); var lfd_bs: usize = @intCast(usize, 9) - @intCast(usize, lfd_bl); pal.markerWrite(lfd_bb[lfd_bs..@intCast(usize, 9)]);
               var lfd_rm: []const u8 = "r"; pal.markerWriteInt(lfd_rm, lf.result);
                 var lf_res_void: u8 = @intCast(u8, 0);
                 var lf_res_ty = hoistedTypeOf(emitter, lf.result);
                 if (lf_res_ty == type_mod.TYPE_VOID) { lf_res_void = @intCast(u8, 1); }
                // F9b: an array-valued field load is not a C scalar assignment.
                // Resolve the field designator once into a scratch text sink and
                // copy the stored array value structurally.
                if (typeIsPlainArray(emitter.registry, lf_res_ty)) {
                    var lf_arr_src: BufferedWriter = bufferedWriterInitFd(@intCast(usize, 0xFFFFFFFF));
                    lf_arr_src.pos = @intCast(usize, 0);
                    bufferedWriterWrite(&lf_arr_src, base);
                    var lf_arr_resolved: u8 = @intCast(u8, 0);
                    var lf_arr_base_ty = hoistedTypeOf(emitter, lf.base);
                    if (lf_arr_base_ty != type_mod.TYPE_UNDEFINED) {
                        var lf_arr_mode: u32 = @intCast(u32, 255);
                        if (resolveFieldAccess(&lf_arr_src, emitter.registry, emitter.interner, emitter.mangler, emitter.current_fn, lf_arr_base_ty, lf.field_id, lf_arr_mode, lf.result, lf.field_name_id, lf.field_type_id) != @intCast(u8, 0)) {
                            lf_arr_resolved = @intCast(u8, 1);
                        }
                    }
                    if (lf_arr_resolved == @intCast(u8, 0)) {
                        var lf_arr_fb: [16]u8 = undefined;
                        var lf_arr_fl = itoa_mod.itoa(lf.field_id, lf_arr_fb[0..]);
                        var lf_arr_fi: u32 = @intCast(u32, @intCast(u32, 15) - lf_arr_fl);
                        var lf_arr_fs: usize = @intCast(usize, lf_arr_fi);
                        var lf_arr_fe: usize = 15;
                        bufferedWriterWrite(&lf_arr_src, ".f_");
                        bufferedWriterWrite(&lf_arr_src, lf_arr_fb[lf_arr_fs..lf_arr_fe]);
                    }
                    emitArrayValueCopy(emitter, lf_res_ty, result, lf_arr_src.buf[0..lf_arr_src.pos], .stored);
                } else if (lf_res_void == @intCast(u8, 0)) {
             if (pal.isMarkersEnabled()) {
                var lfcm: []const u8 = "/*==LF:f"; bufferedWriterWrite(&emitter.writer, lfcm);
                bfWriteU32(&emitter.writer, lf.field_id);
                var lfcm2: []const u8 = " b"; bufferedWriterWrite(&emitter.writer, lfcm2);
                bfWriteU32(&emitter.writer, lf.base);
                var lfcm3: []const u8 = "==*/\n"; bufferedWriterWrite(&emitter.writer, lfcm3);
                }
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
              bufferedWriterWrite(&emitter.writer, result);
              var s: []const u8 = " = ";
              bufferedWriterWrite(&emitter.writer, s);
              // Slice `.ptr` is `unsigned char*` in the layout model, while a
              // Z98 @ptrCast may land it in a `char*` temp; cast to the result
              // type so the assignment is pointer-sign clean.
              if (lf.field_id == type_mod.SLICE_FIELD_PTR and lf_res_ty != type_mod.TYPE_UNDEFINED and lf_res_ty != @intCast(u32, 0xFFFFFFFF)) {
                  if (lf_res_ty < @intCast(u32, emitter.registry.types_len)) {
                      var lf_cty = emitter.registry.types_items[@intCast(usize, lf_res_ty)];
                      if (lf_cty.kind == type_mod.TypeKind.ptr_type or lf_cty.kind == type_mod.TypeKind.many_ptr_type) {
                          var lf_cn = getCTypeName(emitter.registry, emitter.mangler, lf_res_ty);
                          var lf_cp0: []const u8 = "(";
                          bufferedWriterWrite(&emitter.writer, lf_cp0);
                          bufferedWriterWrite(&emitter.writer, lf_cn);
                          var lf_cp1: []const u8 = ")";
                          bufferedWriterWrite(&emitter.writer, lf_cp1);
                      }
                  }
              }
              bufferedWriterWrite(&emitter.writer, base);
              var field_name_resolved: u8 = @intCast(u8, 0);
              var lf_base_ty = hoistedTypeOf(emitter, lf.base);
              if (lf_base_ty != type_mod.TYPE_UNDEFINED) {
                  var lf_bty = emitter.registry.types_items[@intCast(usize, lf_base_ty)];
                  if (lf_bty.kind == type_mod.TypeKind.ptr_type or lf_bty.kind == type_mod.TypeKind.many_ptr_type) {
                      // load_field marks a pointer base resolved before its
                      // (bounds-checked) pointee arm, so a non-resolving pointer
                      // pointee emits nothing rather than the LFU fallback.
                      field_name_resolved = @intCast(u8, 1);
                  }
                  var lf_mode: u32 = @intCast(u32, 255);
                  if (resolveFieldAccess(&emitter.writer, emitter.registry, emitter.interner, emitter.mangler, emitter.current_fn, lf_base_ty, lf.field_id, lf_mode, lf.result, lf.field_name_id, lf.field_type_id) != @intCast(u8, 0)) {
                      field_name_resolved = @intCast(u8, 1);
                  }
              }
              if (field_name_resolved == @intCast(u8, 0)) {
                  var lfu_m: []const u8 = "LFU:f"; pal.markerWriteInt(lfu_m, lf.field_id);
                  if (lf.field_id == type_mod.SLICE_FIELD_PTR) { var pn: []const u8 = ".ptr"; bufferedWriterWrite(&emitter.writer, pn); }
                  else if (lf.field_id == type_mod.SLICE_FIELD_LEN) { var pn: []const u8 = ".len"; bufferedWriterWrite(&emitter.writer, pn); }
                  else {
                      var s2: []const u8 = ".f_";
                      bufferedWriterWrite(&emitter.writer, s2);
                      var fb: [16]u8 = undefined;
                      var fl = itoa_mod.itoa(lf.field_id, fb[0..]);
                      var fn_idx: u32 = @intCast(u32, @intCast(u32, 15) - fl);
                      var fn_start: usize = @intCast(usize, fn_idx);
                      var fn_end: usize = @intCast(usize, 15);
                      bufferedWriterWrite(&emitter.writer, fb[fn_start..fn_end]);
                  }
              }
              var s3: []const u8 = ";\n";
              bufferedWriterWrite(&emitter.writer, s3);
                }
           },
        .store_field => |sf| {
            var base = if (sf.name_id != @intCast(u32, 0) and sf.name_id != @intCast(u32, 0xFFFFFFFF)) nm_mod.nameManglerMintLocal(emitter.mangler, sf.name_id, emitter.current_fn_scope) else resolveTempName(emitter, sf.base);
              var val = resolveTempName(emitter, sf.value);
              // Resolve the complete designator once so the copy destination
              // never reconstructs a bogus `.f_<id>` spelling. This is the same
              // resolver used by `.assign_field`, with `.store_field`'s mode.
              var sf_dst: BufferedWriter = bufferedWriterInitFd(@intCast(usize, 0xFFFFFFFF));
              sf_dst.pos = @intCast(usize, 0);
              var sf_rules = FieldDesignatorRules{ .mode = @intCast(u32, 495), .tuple_manual = false, .tagged_payload_shape = false, .restrict_array_to_aggregate = false, .fallback_f_prefix = false };
              var sf_fd = resolveFieldDesignator(&sf_dst, emitter, base, sf.base, sf.field_id, sf.value, sf.field_name_id, sf.field_type_id, sf_rules);
             if (sf_fd.found == @intCast(u8, 0)) {
                 var fi_buf: [10]u8 = undefined;
                 var fi_l = itoa_mod.itoa(sf.field_id, fi_buf[0..]);
                 var fi_s: usize = @intCast(usize, 9) - @intCast(usize, fi_l);
                 var sf_ice_buf: [64]u8 = undefined;
                 var sf_ice_pos = writeAllInto(sf_ice_buf[0..], 0, "internal: store_field unresolved field (field_id ");
                 sf_ice_pos = writeAllInto(sf_ice_buf[0..], sf_ice_pos, fi_buf[fi_s..@intCast(usize, 9)]);
                 sf_ice_pos = writeAllInto(sf_ice_buf[0..], sf_ice_pos, ")");
                 emitArrayCopyIce(emitter, sf_ice_buf[0..sf_ice_pos]);
              }
             if (sf_fd.is_arr != @intCast(u8, 0)) {
                var sf_not_msg: []const u8 = "internal: array store_field source is not an array value";
                var sf_mm_msg: []const u8 = "internal: array store_field source/destination shape mismatch";
                var sf_form_msg: []const u8 = "internal: invalid array store_field source form";
                emitArrayDesignatorStore(emitter, sf_dst.buf[0..sf_dst.pos], sf_fd.arr_tid, val, sf.value, "_j", false, sf_not_msg, sf_mm_msg, sf_form_msg);
             } else {
                 bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                 bufferedWriterWrite(&emitter.writer, sf_dst.buf[0..sf_dst.pos]);
                 var sf_cast_name: []const u8 = "";
                 if (sf_fd.cast_name.len != @intCast(usize, 0)) {
                     var sf_src_ty: u32 = @intCast(u32, 0xFFFFFFFF);
                     var sf_ssg: u8 = @intCast(u8, 0);
                     if (getTempEffType(emitter, sf.value, &sf_src_ty, &sf_ssg) == @intCast(u8, 1) and type_mod.typeRegistryIsIntKind(emitter.registry, sf_src_ty) != @intCast(u8, 0)) {
                         sf_cast_name = sf_fd.cast_name;
                     }
                 }
                 var s2: []const u8 = " = "; bufferedWriterWrite(&emitter.writer, s2);
                 if (sf_cast_name.len != @intCast(usize, 0)) {
                     var sc0: []const u8 = "("; bufferedWriterWrite(&emitter.writer, sc0);
                     bufferedWriterWrite(&emitter.writer, sf_cast_name);
                     var sc1: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, sc1);
                  }
                  emitValueExpr(emitter, sf.value, @intCast(u32, 0));
                  var s3: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, s3);
              }
          },
          .load_index => |li| {
            var result = resolveTempName(emitter, li.result);
            emitBaseIdxAccess(emitter, li.base, li.index, result, @intCast(u8, 0), li.decay, li.result);
        },
        .load => |l| {
            var vflow_ldv: []const u8 = "VFLOW:ldv\n"; pal.markerWrite(vflow_ldv);
            var ptr = resolveTempName(emitter, l.ptr);
            var result = resolveTempName(emitter, l.result);
            var ld_res_ty = hoistedTypeOf(emitter, l.result);
            if (typeIsPlainArray(emitter.registry, ld_res_ty)) {
                emitArrayValueCopy(emitter, ld_res_ty, result, ptr, .deref);
            } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, result);
                var s: []const u8 = " = *";
                bufferedWriterWrite(&emitter.writer, s);
                bufferedWriterWrite(&emitter.writer, ptr);
                var s2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, s2);
            }
        },
        .store => |s| {
            var ptr = resolveTempName(emitter, s.ptr);
            var st_arr_ty: u32 = @intCast(u32, 0xFFFFFFFF);
            var st_pty: u32 = @intCast(u32, 0xFFFFFFFF);
            var st_psg: u8 = @intCast(u8, 0);
            if (getTempEffType(emitter, s.ptr, &st_pty, &st_psg) == @intCast(u8, 1)) {
                var st_pt = emitter.registry.types_items[@intCast(usize, st_pty)];
                if (st_pt.kind == type_mod.TypeKind.ptr_type or st_pt.kind == type_mod.TypeKind.many_ptr_type) {
                    var st_base = emitter.registry.ptr_items[@intCast(usize, st_pt.payload_idx)].base;
                    if (typeIsPlainArray(emitter.registry, st_base)) {
                        st_arr_ty = st_base;
                    }
                }
            }
            // F9c: an array-result store through a pointer to an array is not a
            // C scalar assignment. Copy to the dereferenced destination using
            // the shared source-temp structural copy.
            if (st_arr_ty != @intCast(u32, 0xFFFFFFFF)) {
                var st_dst: BufferedWriter = bufferedWriterInitFd(@intCast(usize, 0xFFFFFFFF));
                st_dst.pos = @intCast(usize, 0);
                bufferedWriterWrite(&st_dst, "(*");
                bufferedWriterWrite(&st_dst, ptr);
                bufferedWriterWrite(&st_dst, ")");
                var st_val = resolveTempName(emitter, s.value);
                var st_form = arraySourceFormForTemp(emitter, st_arr_ty, s.value);
                emitArrayValueCopy(emitter, st_arr_ty, st_dst.buf[0..st_dst.pos], st_val, st_form);
            } else {
                var st_cast: []const u8 = "";
                if (getTempEffType(emitter, s.ptr, &st_pty, &st_psg) == @intCast(u8, 1)) {
                    var st_pt = emitter.registry.types_items[@intCast(usize, st_pty)];
                    if (st_pt.kind == type_mod.TypeKind.ptr_type or st_pt.kind == type_mod.TypeKind.many_ptr_type) {
                        var st_base = emitter.registry.ptr_items[@intCast(usize, st_pt.payload_idx)].base;
                        if (type_mod.typeRegistryIsPointer(emitter.registry, st_base)) {
                            var st_vty: u32 = @intCast(u32, 0xFFFFFFFF);
                            var st_vsg: u8 = @intCast(u8, 0);
                            if (getTempEffType(emitter, s.value, &st_vty, &st_vsg) == @intCast(u8, 1) and type_mod.typeRegistryIsIntKind(emitter.registry, st_vty) != @intCast(u8, 0)) {
                                st_cast = getCTypeName(emitter.registry, emitter.mangler, st_base);
                            }
                        }
                    }
                }
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var sp: []const u8 = "*";
                bufferedWriterWrite(&emitter.writer, sp);
                bufferedWriterWrite(&emitter.writer, ptr);
                var sp2: []const u8 = " = ";
                bufferedWriterWrite(&emitter.writer, sp2);
                if (st_cast.len != @intCast(usize, 0)) {
                    var st_c0: []const u8 = "(";
                    bufferedWriterWrite(&emitter.writer, st_c0);
                    bufferedWriterWrite(&emitter.writer, st_cast);
                    var st_c1: []const u8 = ")";
                    bufferedWriterWrite(&emitter.writer, st_c1);
                }
                emitValueExpr(emitter, s.value, @intCast(u32, 0));
                var sp3: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, sp3);
            }
        },
        .addr_of => |a| {
            var op = resolveTempName(emitter, a.operand);
            var result = resolveTempName(emitter, a.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, result);
            var s: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, s);
            // M2 T1C-F: explicit cast to the destination pointer type — a
            // borrow of a `const`-qualified global must not discard the
            // qualifier silently (Z98 rejects writes through the loan).
            var ao_ct: []const u8 = "";
            var ao_ty = hoistedTypeOf(emitter, a.result);
            if (ao_ty != @intCast(u32, 0) and @intCast(usize, ao_ty) < emitter.registry.types_len) {
                ao_ct = getCTypeName(emitter.registry, emitter.mangler, ao_ty);
            }
            if (ao_ct.len != @intCast(usize, 0)) {
                var sc0: []const u8 = "(";
                bufferedWriterWrite(&emitter.writer, sc0);
                bufferedWriterWrite(&emitter.writer, ao_ct);
                var sc1: []const u8 = ")";
                bufferedWriterWrite(&emitter.writer, sc1);
            }
            var sa: []const u8 = "&";
            bufferedWriterWrite(&emitter.writer, sa);
            bufferedWriterWrite(&emitter.writer, op);
            var s2: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, s2);
        },
        .addr_of_field => |af| {
            var base = resolveTempName(emitter, af.base);
            var result = resolveTempName(emitter, af.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, result);
            var s: []const u8 = " = &";
            bufferedWriterWrite(&emitter.writer, s);
            bufferedWriterWrite(&emitter.writer, base);
            var af_found: u8 = @intCast(u8, 0);
            var af_base_ty = hoistedTypeOf(emitter, af.base);
            if (af_base_ty != @intCast(u32, 0)) {
                    var bty = emitter.registry.types_items[@intCast(usize, af_base_ty)];
                    var pointee: u32 = af_base_ty;
                    if (bty.kind == type_mod.TypeKind.ptr_type or bty.kind == type_mod.TypeKind.many_ptr_type) {
                        pointee = emitter.registry.ptr_items[@intCast(usize, bty.payload_idx)].base;
                    }
                    // addr_of_field: base is an address temp, so a pointee
                    // struct/union/tuple dereferences with `->` (mode 736 =
                    // 512|32|64|128); a non-struct/union/packed/tuple pointee
                    // stays unresolved -> ICE, matching the original.
                    var af_mode: u32 = @intCast(u32, 736);
                    if (resolveFieldAccess(&emitter.writer, emitter.registry, emitter.interner, emitter.mangler, emitter.current_fn, pointee, af.field_id, af_mode, @intCast(u32, 0), af.field_name_id, af.field_type_id) != @intCast(u8, 0)) {
                        af_found = @intCast(u8, 1);
                    }
            }
            if (af_found == @intCast(u8, 0)) {
                var af_m: []const u8 = "internal: addr_of_field unresolved base field (field_id ";
                var af_b: [10]u8 = undefined;
                var af_l = itoa_mod.itoa(af.field_id, af_b[0..]);
                var af_s: usize = @intCast(usize, 9) - @intCast(usize, af_l);
                var af_e: []const u8 = ")";
                var parts: [3][]const u8 = [3][]const u8{ af_m, af_b[af_s..@intCast(usize, 9)], af_e };
                var msg = diag_mod.diagnosticBuilderMakeMsg(emitter.interner, &parts[0], @intCast(u32, 3));
                diag_mod.diagnosticCollectorAdd(emitter.diag, @intCast(u8, 0), @intCast(u16, @enumToInt(diag_mod.ErrorCode.ERR_9001_ICE)), @intCast(u32, 0), @intCast(u32, 0), @intCast(u32, 0), msg);
                diag_mod.diagnosticCollectorFlushAndExit(emitter.diag, @intCast(u32, 3));
            }
            var s2: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, s2);
        },
         .binary => |b| {
              var bin_m: []const u8 = "BIN:d"; pal.markerWrite(bin_m);
              var bin_db: [10]u8 = undefined; var bin_dl = itoa_mod.itoa(b.result, bin_db[0..]); var bin_ds: usize = @intCast(usize, 9) - @intCast(usize, bin_dl); pal.markerWrite(bin_db[bin_ds..@intCast(usize, 9)]);
              var bin_lm: []const u8 = "l"; pal.markerWrite(bin_lm);
              var bin_lb: [10]u8 = undefined; var bin_ll = itoa_mod.itoa(b.lhs, bin_lb[0..]); var bin_ls: usize = @intCast(usize, 9) - @intCast(usize, bin_ll); pal.markerWrite(bin_lb[bin_ls..@intCast(usize, 9)]);
               var bin_rm: []const u8 = "r"; pal.markerWriteInt(bin_rm, b.rhs);
             var result = resolveTempName(emitter, b.result);
            var lhs = resolveTempName(emitter, b.lhs);
            if (b.rhs < @intCast(u32, 1000) and b.rhs != @intCast(u32, 0)) {
                var instc_br_m: []const u8 = "INSTC:brhs"; pal.markerWriteInt(instc_br_m, b.rhs);
            }
            var rhs = resolveTempName(emitter, b.rhs);
            if (b.op >= @intCast(u8, 16)) {
                // P6 (Amendment 5 ruling 2): the operation's semantic type is a
                // lowering-recorded fact (`result_type`/`width`/`is_signed` on
                // the inst; the emit-time `getTempTypeInfo` re-derivation and
                // the sat void/int-lit re-check are deleted).
                var wty: u32 = b.result_type;
                var wsg: u8 = b.is_signed;
                if (b.op >= @intCast(u8, 19)) {
                    emitSatBinary(emitter, b.op, lhs, rhs, result, b.result_type, b.width, b.is_signed);
                } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, result);
                var eqs: []const u8 = " = ";
                bufferedWriterWrite(&emitter.writer, eqs);
                var sp: []const u8 = " ";
                if (wsg != @intCast(u8, 0)) {
                    var o1: []const u8 = "("; bufferedWriterWrite(&emitter.writer, o1);
                    var ct = getCTypeName(emitter.registry, emitter.mangler, wty);
                    bufferedWriterWrite(&emitter.writer, ct);
                    var o2: []const u8 = ")(("; bufferedWriterWrite(&emitter.writer, o2);
                    var ut = getUnsignedCTypeName(emitter.registry, emitter.mangler, wty);
                    bufferedWriterWrite(&emitter.writer, ut);
                    var o3: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, o3);
                    emitValueExpr(emitter, b.lhs, @intCast(u32, 0));
                    bufferedWriterWrite(&emitter.writer, sp);
                    var wop = getBinOpStr(b.op);
                    bufferedWriterWrite(&emitter.writer, wop);
                    bufferedWriterWrite(&emitter.writer, sp);
                    var o3c: []const u8 = "("; bufferedWriterWrite(&emitter.writer, o3c);
                    bufferedWriterWrite(&emitter.writer, ut);
                    var o3b: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, o3b);
                    emitValueExpr(emitter, b.rhs, @intCast(u32, 0));
                    var o4: []const u8 = ")"; bufferedWriterWrite(&emitter.writer, o4);
                } else {
                    emitValueExpr(emitter, b.lhs, @intCast(u32, 0));
                    bufferedWriterWrite(&emitter.writer, sp);
                    var wop = getBinOpStr(b.op);
                    bufferedWriterWrite(&emitter.writer, wop);
                    bufferedWriterWrite(&emitter.writer, sp);
                    emitValueExpr(emitter, b.rhs, @intCast(u32, 0));
                }
                var s2: []const u8 = ";\n"; bufferedWriterWrite(&emitter.writer, s2);
                }
            } else {
            var lhs_is_tag: u8 = @intCast(u8, 0);
            var rhs_is_tag: u8 = @intCast(u8, 0);
            if (b.op == @intCast(u8, 10) or b.op == @intCast(u8, 11)) {
                var lhs_ht_id = hoistedTypeOf(emitter, b.lhs);
                if (lhs_ht_id != @intCast(u32, 0)) {
                    var lty = emitter.registry.types_items[@intCast(usize, lhs_ht_id)];
                    if (lty.kind == type_mod.TypeKind.tagged_union_type) { lhs_is_tag = @intCast(u8, 1); }
                }
                var rhs_ht_id = hoistedTypeOf(emitter, b.rhs);
                if (rhs_ht_id != @intCast(u32, 0)) {
                    var rty = emitter.registry.types_items[@intCast(usize, rhs_ht_id)];
                    if (rty.kind == type_mod.TypeKind.tagged_union_type) { rhs_is_tag = @intCast(u8, 1); }
                }
            }
            var bnr_m: []const u8 = "BNR:r"; pal.markerWrite(bnr_m);
            var bnr_rb: [10]u8 = undefined; var bnr_rl = itoa_mod.itoa(@intCast(u32, result.len), bnr_rb[0..]); var bnr_rs: usize = @intCast(usize, 9) - @intCast(usize, bnr_rl); pal.markerWrite(bnr_rb[bnr_rs..@intCast(usize, 9)]);
            var bnr_lm: []const u8 = "l"; pal.markerWrite(bnr_lm);
            var bnr_lb: [10]u8 = undefined; var bnr_ll = itoa_mod.itoa(@intCast(u32, lhs.len), bnr_lb[0..]); var bnr_ls: usize = @intCast(usize, 9) - @intCast(usize, bnr_ll); pal.markerWrite(bnr_lb[bnr_ls..@intCast(usize, 9)]);
            var bnr_rm: []const u8 = "R"; pal.markerWriteInt(bnr_rm, @intCast(u32, rhs.len));
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, result);
            var s: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, s);
            emitBinRvalueText(emitter, b.op, b.lhs, b.rhs, lhs, rhs, @intCast(u32, 0), lhs_is_tag, rhs_is_tag, inst_bb, inst_ii);
            var s2: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, s2);
            }
            // A18: arbitrary-width normalization moved to a separate
            // `width_wrap` LIR op emitted by lowering (byte-identical text).
        },
        .unary => |u| {
            var result = resolveTempName(emitter, u.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, result);
            var s: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, s);
            emitUnaryRvalue(emitter, u.op, u.operand, u.result, @intCast(u32, 0));
            var s2: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, s2);
            // A18: arbitrary-width normalization moved to a separate
            // `width_wrap` LIR op emitted by lowering (byte-identical text).
        },
        .int_const => |ic| {
            var result = resolveTempName(emitter, ic.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, result);
            var ht_found_tid: u32 = @intCast(u32, 0);
            ht_found_tid = type_mod.TYPE_USIZE;
            var ict_found = hoistedTypeOf(emitter, ic.result);
            if (ict_found != @intCast(u32, 0)) { ht_found_tid = ict_found; }
            var temp_type_id = planConstCarrierAt(emitter, inst_bb, inst_ii, ht_found_tid);
            var ict_bty = emitter.registry.types_items[@intCast(usize, temp_type_id)];
            var ict_prefix: []const u8 = " = ";
            if (ict_bty.kind == type_mod.TypeKind.tagged_union_type) {
                var tag_dot: []const u8 = ".tag = ";
                ict_prefix = tag_dot;
            }
            writeIntConstRvalue(emitter, ic.value, temp_type_id, ict_prefix);
            var s2: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, s2);
        },
        .enum_const => |ec| {
            var result = resolveTempName(emitter, ec.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, result);
            var s: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, s);
            var e_name = getCTypeName(emitter.registry, emitter.mangler, ec.type_id);
            bufferedWriterWrite(&emitter.writer, e_name);
            var us: []const u8 = "_";
            bufferedWriterWrite(&emitter.writer, us);
            var mem_name = interner_mod.stringInternerGet(emitter.interner, ec.member_name_id);
            bufferedWriterWrite(&emitter.writer, mem_name);
            var sc: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, sc);
        },
        .float_const => |fc| {
            var result = resolveTempName(emitter, fc.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, result);
            var s: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, s);
            var buf: [64]u8 = undefined;
            var fb = format_mod.formatF64(fc.value, buf[0..], 64);
            var dx2s: []const u8 = "D2:"; pal.measureMarkerWrite(dx2s);
            pal.measureMarkerWrite(fb);
            var dx2n: []const u8 = "\n"; pal.measureMarkerWrite(dx2n);
            bufferedWriterWrite(&emitter.writer, fb);
            var s2: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, s2);
        },
        .string_const => |sc| {
            var result = resolveTempName(emitter, sc.result);
            var str = interner_mod.stringInternerGet(emitter.interner, sc.string_id);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, result);
            var s: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, s);
            // A C string literal has type `char*`; cast it to the destination
            // pointer spelling (normally `unsigned char*`) at the origin so the
            // emitted assignment is pointer-sign clean.
            var sc_tid = getTempTypeByIndex(emitter, sc.result);
            if (sc_tid != @intCast(u32, 0xFFFFFFFF)) {
                var sc_ty = emitter.registry.types_items[@intCast(usize, sc_tid)];
                if (sc_ty.kind == type_mod.TypeKind.ptr_type or sc_ty.kind == type_mod.TypeKind.many_ptr_type) {
                    var sc_ct = getCTypeName(emitter.registry, emitter.mangler, sc_tid);
                    var sc_c0: []const u8 = "(";
                    bufferedWriterWrite(&emitter.writer, sc_c0);
                    bufferedWriterWrite(&emitter.writer, sc_ct);
                    var sc_c1: []const u8 = ")";
                    bufferedWriterWrite(&emitter.writer, sc_c1);
                }
            }
            emitCStringLiteralEx(&emitter.writer, str, kStrEscConst);
            var s2: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, s2);
        },
        .null_const => |nc| {
            var result = resolveTempName(emitter, nc.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var nct = getTempTypeByIndex(emitter, nc.result);
            if (nct != @intCast(u32, 0xFFFFFFFF) and emitter.registry.types_items[@intCast(usize, nct)].kind == type_mod.TypeKind.optional_type) {
                bufferedWriterWrite(&emitter.writer, result);
                var sno: []const u8 = ".has_value = 0;\n";
                bufferedWriterWrite(&emitter.writer, sno);
            } else if (nct != @intCast(u32, 0xFFFFFFFF) and emitter.registry.types_items[@intCast(usize, nct)].kind == type_mod.TypeKind.null_type) {
                bufferedWriterWrite(&emitter.writer, result);
                var snz: []const u8 = " = 0;\n";
                bufferedWriterWrite(&emitter.writer, snz);
            } else {
                bufferedWriterWrite(&emitter.writer, result);
                var s: []const u8 = " = NULL;\n";
                bufferedWriterWrite(&emitter.writer, s);
            }
        },
        .set_optional_null => |sn| {
            var sres = resolveTempName(emitter, sn.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, sres);
            var sohv: []const u8 = ".has_value = 0;\n";
            bufferedWriterWrite(&emitter.writer, sohv);
        },
        .bool_const => |bc| {
            var result = resolveTempName(emitter, bc.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, result);
            if (bc.value != @intCast(u8, 0)) {
                var s: []const u8 = " = 1;\n";
                bufferedWriterWrite(&emitter.writer, s);
            } else {
                var s: []const u8 = " = 0;\n";
                bufferedWriterWrite(&emitter.writer, s);
            }
        },
        .undefined_const => |uc| {
            var result = resolveTempName(emitter, uc.result);
            var uct_m: []const u8 = "UCT:r"; pal.markerWrite(uct_m);
            var uct_rb: [10]u8 = undefined; var uct_rl = itoa_mod.itoa(uc.result, uct_rb[0..]); var uct_rs: usize = @intCast(usize, 9) - @intCast(usize, uct_rl); pal.markerWrite(uct_rb[uct_rs..@intCast(usize, 9)]);
            var uct_tm: []const u8 = "t"; pal.markerWriteInt(uct_tm, uc.type_id);
            var uct_ty = emitter.registry.types_items[@intCast(usize, uc.type_id)];
            // A17: the `-fsafe` poison decision moved to lowering (`poison_init`);
            // this arm only renders the historical `-ffast` deterministic zeroing.
            if (uct_ty.kind == type_mod.TypeKind.array_type) {
                 var uap = emitter.registry.array_items[@intCast(usize, uct_ty.payload_idx)];
                 var uct_elem_ty = emitter.registry.types_items[@intCast(usize, uap.elem)];
                 if (uct_elem_ty.kind == type_mod.TypeKind.array_type or
                     uct_elem_ty.kind == type_mod.TypeKind.slice_type or
                     uct_elem_ty.kind == type_mod.TypeKind.optional_type or
                     uct_elem_ty.kind == type_mod.TypeKind.union_type or
                     uct_elem_ty.kind == type_mod.TypeKind.packed_union_type or
                     uct_elem_ty.kind == type_mod.TypeKind.tuple_type or
                     uct_elem_ty.kind == type_mod.TypeKind.error_union_type) {
                     // Task 2f-F / Task 6b-F: an aggregate element (nested array,
                     // slice, optional, union, tuple, or error union) is zeroed
                     // byte-wise; a row-by-row `result[_i] = 0;` would assign a
                     // scalar to an aggregate (illegal C89).
                     emitArrayByteZeroLoop(&emitter.writer, emitter.indent, result);
                 } else {
                 var loop_begin: []const u8 = "{\n";
                 bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                 bufferedWriterWrite(&emitter.writer, loop_begin);
                 var uap_zi = arrLoopDeclSigned(uap.length);
                 bufferedWriterWrite(&emitter.writer, uap_zi);
                 var loop_cond: []const u8 = "    while (_i < ";
                 bufferedWriterWrite(&emitter.writer, loop_cond);
                 bfWriteU32(&emitter.writer, uap.length);
                 var loop_body: []const u8 = ") {\n        ";
                 bufferedWriterWrite(&emitter.writer, loop_body);
                 var elem_ty = emitter.registry.types_items[@intCast(usize, uap.elem)];
                 if (elem_ty.kind == type_mod.TypeKind.tagged_union_type) {
                     bufferedWriterWrite(&emitter.writer, result);
                     var lb_tu: []const u8 = "[_i].tag = 0;\n        _i++;\n    }\n}\n";
                     bufferedWriterWrite(&emitter.writer, lb_tu);
               } else if (elem_ty.kind == type_mod.TypeKind.struct_type) {
                      var ucs_m: []const u8 = "UCS:e"; pal.markerWriteInt(ucs_m, uap.elem);
                      var final_ender: []const u8 = "_i++;\n    }\n}\n";
                      var st = emitter.registry.st_items[@intCast(usize, elem_ty.payload_idx)];
                      var sfi: usize = @intCast(usize, 0);
                      while (sfi < @intCast(usize, st.fields_count)) : (sfi += @intCast(usize, 1)) {
                          var sfe = emitter.registry.fe_items[@intCast(usize, st.fields_start) + sfi];
                          var sfety = emitter.registry.types_items[@intCast(usize, sfe.type_id)];
                          if (sfety.kind == type_mod.TypeKind.array_type) {
                               var sfap = emitter.registry.array_items[@intCast(usize, sfety.payload_idx)];
                               var sfap_et = emitter.registry.types_items[@intCast(usize, sfap.elem)];
                               if (sfap_et.kind == type_mod.TypeKind.array_type or
                                   sfap_et.kind == type_mod.TypeKind.slice_type or
                                   sfap_et.kind == type_mod.TypeKind.optional_type or
                                   sfap_et.kind == type_mod.TypeKind.struct_type or
                                   sfap_et.kind == type_mod.TypeKind.union_type or
                                   sfap_et.kind == type_mod.TypeKind.packed_union_type or
                                   sfap_et.kind == type_mod.TypeKind.tagged_union_type or
                                   sfap_et.kind == type_mod.TypeKind.tuple_type or
                                   sfap_et.kind == type_mod.TypeKind.error_union_type) {
                                   var slpazfn: []const u8 = nm_mod.nameManglerMintField(emitter.mangler, sfe.name_id, uap.elem);
                                   emitUndefinedFieldByteZero(&emitter.writer, result, slpazfn);
                               } else {
                                   var slpbo: []const u8 = "{\n";
                                   bufferedWriterWrite(&emitter.writer, slpbo);
                                   var slpb = arrLoopDeclSignedK(sfap.length);
                                   bufferedWriterWrite(&emitter.writer, slpb);
                                   var slpw: []const u8 = "    while (_k < ";
                                   bufferedWriterWrite(&emitter.writer, slpw);
                                   bfWriteU32(&emitter.writer, sfap.length);
                                   var slpb2: []const u8 = ") {\n        ";
                                   bufferedWriterWrite(&emitter.writer, slpb2);
                                   bufferedWriterWrite(&emitter.writer, result);
                                   var slpd: []const u8 = "[_i].";
                                   bufferedWriterWrite(&emitter.writer, slpd);
                                   var slpfn: []const u8 = nm_mod.nameManglerMintField(emitter.mangler, sfe.name_id, uap.elem);
                                   bufferedWriterWrite(&emitter.writer, slpfn);
                                   var slpb3: []const u8 = "[_k] = 0;\n        _k++;\n    }\n        }\n        ";
                                   bufferedWriterWrite(&emitter.writer, slpb3);
                               }
                          } else if (sfety.kind == type_mod.TypeKind.slice_type) {
                              // Task 6b-F: a slice field is an aggregate; zero its
                              // two C fields instead of `field = 0;` (illegal C89).
                              bufferedWriterWrite(&emitter.writer, result);
                              var sldp: []const u8 = "[_i].";
                              bufferedWriterWrite(&emitter.writer, sldp);
                              var slfnp: []const u8 = nm_mod.nameManglerMintField(emitter.mangler, sfe.name_id, uap.elem);
                              bufferedWriterWrite(&emitter.writer, slfnp);
                              var slepp: []const u8 = ".ptr = 0; ";
                              bufferedWriterWrite(&emitter.writer, slepp);
                              bufferedWriterWrite(&emitter.writer, result);
                              bufferedWriterWrite(&emitter.writer, sldp);
                              bufferedWriterWrite(&emitter.writer, slfnp);
                              var slepl: []const u8 = ".len = 0;\n        ";
                              bufferedWriterWrite(&emitter.writer, slepl);
                          } else if (sfety.kind == type_mod.TypeKind.optional_type) {
                              // Task 6b-F: an optional field is an aggregate; zero
                              // its `has_value` flag instead of `field = 0;`.
                              bufferedWriterWrite(&emitter.writer, result);
                              var sldo: []const u8 = "[_i].";
                              bufferedWriterWrite(&emitter.writer, sldo);
                              var slfno: []const u8 = nm_mod.nameManglerMintField(emitter.mangler, sfe.name_id, uap.elem);
                              bufferedWriterWrite(&emitter.writer, slfno);
                              var sleo: []const u8 = ".has_value = 0;\n        ";
                              bufferedWriterWrite(&emitter.writer, sleo);
                          } else if (sfety.kind == type_mod.TypeKind.struct_type or
                                     sfety.kind == type_mod.TypeKind.union_type or
                                     sfety.kind == type_mod.TypeKind.packed_union_type or
                                     sfety.kind == type_mod.TypeKind.tagged_union_type or
                                     sfety.kind == type_mod.TypeKind.tuple_type or
                                     sfety.kind == type_mod.TypeKind.error_union_type) {
                              var slpafn: []const u8 = nm_mod.nameManglerMintField(emitter.mangler, sfe.name_id, uap.elem);
                              emitUndefinedFieldByteZero(&emitter.writer, result, slpafn);
                          } else {
                              bufferedWriterWrite(&emitter.writer, result);
                              var sld: []const u8 = "[_i].";
                              bufferedWriterWrite(&emitter.writer, sld);
                              var slfn: []const u8 = nm_mod.nameManglerMintField(emitter.mangler, sfe.name_id, uap.elem);
                              bufferedWriterWrite(&emitter.writer, slfn);
                              var sle: []const u8 = " = 0;\n        ";
                              bufferedWriterWrite(&emitter.writer, sle);
                          }
                      }
                      bufferedWriterWrite(&emitter.writer, final_ender);
                   } else {
                      bufferedWriterWrite(&emitter.writer, result);
                      var lb: []const u8 = "[_i] = 0;\n        _i++;\n    }\n}\n";
                      bufferedWriterWrite(&emitter.writer, lb);
                  }
                  }
             } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, result);
                var s: []const u8 = " = 0;\n";
                bufferedWriterWrite(&emitter.writer, s);
            }
        },
        .poison_init => |pi| {
            // A17: dumb mapping of the lowering-set `-fsafe` poison decision to
            // the runtime helper (no emitter-side mode read).
            var result = resolveTempName(emitter, pi.result);
            var uct_m: []const u8 = "UCT:r"; pal.markerWriteInt(uct_m, pi.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var pz0: []const u8 = "zig_poison_fill((void*)&";
            bufferedWriterWrite(&emitter.writer, pz0);
            bufferedWriterWrite(&emitter.writer, result);
            var pz1: []const u8 = ", (unsigned int)sizeof ";
            bufferedWriterWrite(&emitter.writer, pz1);
            bufferedWriterWrite(&emitter.writer, result);
            var pz2: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, pz2);
        },
         .call => |c| {
            var result = resolveTempName(emitter, c.result);
            var callee = resolveTempName(emitter, c.callee);
            var is_void: u8 = @intCast(u8, 0);
            var is_hidden_array: u8 = @intCast(u8, 0);
            var callee_ret = tempCalleeFnReturnType(emitter, c.callee);
            if (callee_ret == type_mod.TYPE_VOID) { is_void = @intCast(u8, 1); }
            if (typeIsPlainArray(emitter.registry, callee_ret)) { is_hidden_array = @intCast(u8, 1); }
            if (c.args_count > @intCast(u32, 0)) {
                var ad_m: []const u8 = "AD:a"; pal.markerWrite(ad_m);
                var ad_ab: [20]u8 = undefined; var ad_al = itoa_mod.itoa(c.args_count, ad_ab[0..]); var ad_as: usize = @intCast(usize, 19) - @intCast(usize, ad_al); pal.markerWrite(ad_ab[ad_as..@intCast(usize, 19)]);
            }
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            if (is_hidden_array != @intCast(u8, 0)) {
                bufferedWriterWrite(&emitter.writer, callee);
                var hp: []const u8 = "(&";
                bufferedWriterWrite(&emitter.writer, hp);
                bufferedWriterWrite(&emitter.writer, result);
                if (c.args_count > @intCast(u32, 0)) {
                    var hcm: []const u8 = ", ";
                    bufferedWriterWrite(&emitter.writer, hcm);
                }
                emitCallArgs(emitter, c.args_start, c.args_count);
                var hs: []const u8 = ");\n";
                bufferedWriterWrite(&emitter.writer, hs);
            } else {
                var cd_dead: u8 = @intCast(u8, 0);
                if (is_void == @intCast(u8, 0)) {
                    if (dceTempIsDead(emitter, c.result)) { cd_dead = @intCast(u8, 1); }
                }
                if (cd_dead == @intCast(u8, 1)) {
                    var vp: []const u8 = "(void)";
                    bufferedWriterWrite(&emitter.writer, vp);
                } else if (is_void == @intCast(u8, 0)) {
                    bufferedWriterWrite(&emitter.writer, result);
                    var s: []const u8 = " = ";
                    bufferedWriterWrite(&emitter.writer, s);
                }
                bufferedWriterWrite(&emitter.writer, callee);
                var sp: []const u8 = "(";
                bufferedWriterWrite(&emitter.writer, sp);
                emitCallArgs(emitter, c.args_start, c.args_count);
                var s2: []const u8 = ");\n";
                bufferedWriterWrite(&emitter.writer, s2);
            }
        },
         .call_direct => |c_slot| {
            var c = lir_mod.lirSideGetCallDirect(emitter.current_fn, c_slot);
            if (pal.isMarkersEnabled()) {
            var mkc: []const u8 = "/*==MARKER_CALL n=";
            bufferedWriterWrite(&emitter.writer, mkc);
            var mknb: [10]u8 = undefined; var mknl = itoa_mod.itoa(c.name_id, mknb[0..]); var mkns: usize = @intCast(usize, 9) - @intCast(usize, mknl);
            bufferedWriterWrite(&emitter.writer, mknb[mkns..@intCast(usize, 9)]);
            var mkmk: []const u8 = " m=";
            bufferedWriterWrite(&emitter.writer, mkmk);
            var mkmmb: [10]u8 = undefined; var mkmml = itoa_mod.itoa(c.module_id, mkmmb[0..]); var mkmms: usize = @intCast(usize, 9) - @intCast(usize, mkmml);
            bufferedWriterWrite(&emitter.writer, mkmmb[mkmms..@intCast(usize, 9)]);
            var mkend: []const u8 = "==*/\n";
            bufferedWriterWrite(&emitter.writer, mkend);
            }
             var mangled_id = nm_mod.nameManglerMangle(emitter.mangler, c.name_id, @intCast(u8, 0), c.module_id);
             var fn_name = interner_mod.stringInternerGet(emitter.interner, mangled_id);
              if (c.is_extern == @intCast(u8, 1)) { var orig_c = interner_mod.stringInternerGet(emitter.interner, c.name_id); fn_name = orig_c; }
              // P6: the callee fn type id is a lowering-recorded fact on the
              // side entry (the emit-time `findCalleeFnTypeId` scan is gone).
              var cd_callee_tid = c.fn_type_id;
              if (hiddenResultEligible(emitter, c.return_type, c.is_extern, @intCast(u8, 0))) {
                 var hres = resolveTempName(emitter, c.result);
                 bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                 emitCalleeExpr(emitter, cd_callee_tid, fn_name, emitter.current_fn.module_id, c.is_extern);
                 var hsp: []const u8 = "(&";
                 bufferedWriterWrite(&emitter.writer, hsp);
                 bufferedWriterWrite(&emitter.writer, hres);
                 if (c.args_count > @intCast(u32, 0)) {
                     var hcm: []const u8 = ", ";
                     bufferedWriterWrite(&emitter.writer, hcm);
                 }
                 emitCallArgs(emitter, c.args_start, c.args_count);
                 var hs: []const u8 = ");\n";
                 bufferedWriterWrite(&emitter.writer, hs);
                 return;
              }
              if (dceTempIsDead(emitter, c.result)) {
                 bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                 var vp: []const u8 = "(void)";
                 bufferedWriterWrite(&emitter.writer, vp);
                 emitCalleeExpr(emitter, cd_callee_tid, fn_name, emitter.current_fn.module_id, c.is_extern);
                 var sp2: []const u8 = "(";
                 bufferedWriterWrite(&emitter.writer, sp2);
                 emitCallArgs(emitter, c.args_start, c.args_count);
                 var s2c: []const u8 = ");\n";
                 bufferedWriterWrite(&emitter.writer, s2c);
                 return;
              }
             var dc2_nm: []const u8 = "DC2:N"; pal.markerWriteInt(dc2_nm, c.name_id);
             bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
              var dcr_m: []const u8 = "DC2:r"; pal.markerWriteInt(dcr_m, c.result);
               var vfcd_m: []const u8 = "VFLOW:cdv\n"; pal.markerWrite(vfcd_m);
               var need_wrap: u8 = @intCast(u8, 0);
               var wrap_kind: u8 = @intCast(u8, 0);
               var wrap_pay_void: u8 = @intCast(u8, 0);
               if (c.is_extern == @intCast(u8, 1) and c.return_type != type_mod.TYPE_VOID) {
                   var rt_ty = emitter.registry.types_items[@intCast(usize, c.return_type)];
                   if (rt_ty.kind == type_mod.TypeKind.optional_type) {
                       need_wrap = @intCast(u8, 1);
                       wrap_kind = @intCast(u8, 1);
                       var op = emitter.registry.opt_items[@intCast(usize, rt_ty.payload_idx)];
                       var pay_ty = emitter.registry.types_items[@intCast(usize, op.payload)];
                       if (pay_ty.kind == type_mod.TypeKind.void_type) { wrap_pay_void = @intCast(u8, 1); }
                   } else if (rt_ty.kind == type_mod.TypeKind.error_union_type) {
                       need_wrap = @intCast(u8, 1);
                       wrap_kind = @intCast(u8, 2);
                       var eu = emitter.registry.eu_items[@intCast(usize, rt_ty.payload_idx)];
                       var pay_ty = emitter.registry.types_items[@intCast(usize, eu.payload)];
                       if (pay_ty.kind == type_mod.TypeKind.void_type) { wrap_pay_void = @intCast(u8, 1); }
                   }
               }
               if (need_wrap == @intCast(u8, 1)) {
                   var result = resolveTempName(emitter, c.result);
                    if (wrap_kind == @intCast(u8, 1)) {
                         if (wrap_pay_void == @intCast(u8, 0)) {
                            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                            bufferedWriterWrite(&emitter.writer, result);
                            var l2: []const u8 = ".value = ";
                            bufferedWriterWrite(&emitter.writer, l2);
                            var cd_rt = emitter.registry.types_items[@intCast(usize, c.return_type)];
                            var cd_pay: u32 = @intCast(u32, 0);
                            if (cd_rt.kind == type_mod.TypeKind.optional_type) {
                                var cd_op = emitter.registry.opt_items[@intCast(usize, cd_rt.payload_idx)];
                                cd_pay = cd_op.payload;
                            }
                            if (cd_pay != @intCast(u32, 0) and (emitter.registry.types_items[@intCast(usize, cd_pay)].kind == type_mod.TypeKind.ptr_type or emitter.registry.types_items[@intCast(usize, cd_pay)].kind == type_mod.TypeKind.many_ptr_type)) {
                                var cd_c0: []const u8 = "(";
                                bufferedWriterWrite(&emitter.writer, cd_c0);
                                var cd_pc = getCTypeName(emitter.registry, emitter.mangler, cd_pay);
                                bufferedWriterWrite(&emitter.writer, cd_pc);
                                var cd_c1: []const u8 = ")";
                                bufferedWriterWrite(&emitter.writer, cd_c1);
                            }
                            emitCalleeExpr(emitter, cd_callee_tid, fn_name, emitter.current_fn.module_id, c.is_extern);
                            var sp: []const u8 = "(";
                            bufferedWriterWrite(&emitter.writer, sp);
                            emitCallArgs(emitter, c.args_start, c.args_count);
                            var s2: []const u8 = ");\n";
                            bufferedWriterWrite(&emitter.writer, s2);
                            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                            bufferedWriterWrite(&emitter.writer, result);
                            var l1: []const u8 = ".has_value = ";
                            bufferedWriterWrite(&emitter.writer, l1);
                            bufferedWriterWrite(&emitter.writer, result);
                            var l3: []const u8 = ".value != 0;\n";
                            bufferedWriterWrite(&emitter.writer, l3);
                        } else {
                            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                            bufferedWriterWrite(&emitter.writer, result);
                            var l1: []const u8 = ".has_value = 1;\n";
                            bufferedWriterWrite(&emitter.writer, l1);
                            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                            emitCalleeExpr(emitter, cd_callee_tid, fn_name, emitter.current_fn.module_id, c.is_extern);
                            var sp: []const u8 = "(";
                            bufferedWriterWrite(&emitter.writer, sp);
                            emitCallArgs(emitter, c.args_start, c.args_count);
                            var s2: []const u8 = ");\n";
                            bufferedWriterWrite(&emitter.writer, s2);
                        }
                    } else {
                       bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                       bufferedWriterWrite(&emitter.writer, result);
                       var l1: []const u8 = ".is_error = 0;\n";
                       bufferedWriterWrite(&emitter.writer, l1);
                       if (wrap_pay_void == @intCast(u8, 0)) {
                           bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                           bufferedWriterWrite(&emitter.writer, result);
                            var l2: []const u8 = ".data.payload = ";
                            bufferedWriterWrite(&emitter.writer, l2);
                            emitCalleeExpr(emitter, cd_callee_tid, fn_name, emitter.current_fn.module_id, c.is_extern);
                           var sp: []const u8 = "(";
                           bufferedWriterWrite(&emitter.writer, sp);
                           emitCallArgs(emitter, c.args_start, c.args_count);
                           var s2: []const u8 = ");\n";
                           bufferedWriterWrite(&emitter.writer, s2);
                       } else {
                           bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                           emitCalleeExpr(emitter, cd_callee_tid, fn_name, emitter.current_fn.module_id, c.is_extern);
                           var sp: []const u8 = "(";
                           bufferedWriterWrite(&emitter.writer, sp);
                           emitCallArgs(emitter, c.args_start, c.args_count);
                           var s2: []const u8 = ");\n";
                           bufferedWriterWrite(&emitter.writer, s2);
                       }
                   }
               } else {
               if (c.return_type != type_mod.TYPE_VOID) {
                var result = resolveTempName(emitter, c.result);
                bufferedWriterWrite(&emitter.writer, result);
                var s: []const u8 = " = ";
                 bufferedWriterWrite(&emitter.writer, s);
             }
             emitCalleeExpr(emitter, cd_callee_tid, fn_name, emitter.current_fn.module_id, c.is_extern);
             var sp: []const u8 = "(";
            bufferedWriterWrite(&emitter.writer, sp);
            emitCallArgs(emitter, c.args_start, c.args_count);
            var s2: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, s2);
               }
        },
         .tail_call => |tc_slot| {
            var tc = lir_mod.lirSideGetTailCall(emitter.current_fn, tc_slot);
            var fn_name: []const u8 = undefined;
            if (tc.is_indirect == @intCast(u8, 1)) {
                fn_name = resolveTempName(emitter, tc.callee);
            } else {
                var mangled_id = nm_mod.nameManglerMangle(emitter.mangler, tc.callee, @intCast(u8, 0), tc.module_id);
                fn_name = interner_mod.stringInternerGet(emitter.interner, mangled_id);
            }
            if (tc.is_extern == @intCast(u8, 1)) {
                var orig_c = interner_mod.stringInternerGet(emitter.interner, tc.callee);
                fn_name = orig_c;
            }
            var tc_callee_tid: u32 = @intCast(u32, 0xFFFFFFFF);
            if (tc.is_indirect == @intCast(u8, 0)) {
                // P6: the callee fn type id is a lowering-recorded fact on the
                // side entry (the emit-time `findCalleeFnTypeId` scan is gone).
                tc_callee_tid = tc.fn_type_id;
            }
            if (tailCallForwardsHiddenResult(emitter, emitter.current_fn, tc)) {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                emitCalleeExpr(emitter, tc_callee_tid, fn_name, emitter.current_fn.module_id, tc.is_extern);
                var hto: []const u8 = "(";
                bufferedWriterWrite(&emitter.writer, hto);
                var htr: []const u8 = "Z98_array_result";
                bufferedWriterWrite(&emitter.writer, htr);
                if (tc.args_count > @intCast(u32, 0)) {
                    var htc: []const u8 = ", ";
                    bufferedWriterWrite(&emitter.writer, htc);
                }
                emitCallArgs(emitter, tc.args_start, tc.args_count);
                var hte: []const u8 = ");\n";
                bufferedWriterWrite(&emitter.writer, hte);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var htr2: []const u8 = "return;\n";
                bufferedWriterWrite(&emitter.writer, htr2);
                return;
            }
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            if (tc.return_type != type_mod.TYPE_VOID) {
                var result = resolveTempName(emitter, tc.result);
                bufferedWriterWrite(&emitter.writer, result);
                var eq: []const u8 = " = ";
                bufferedWriterWrite(&emitter.writer, eq);
            }
            emitCalleeExpr(emitter, tc_callee_tid, fn_name, emitter.current_fn.module_id, tc.is_extern);
            var op: []const u8 = "(";
            bufferedWriterWrite(&emitter.writer, op);
            emitCallArgs(emitter, tc.args_start, tc.args_count);
            var cl: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, cl);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            if (tc.return_type != type_mod.TYPE_VOID) {
                var r: []const u8 = "return ";
                bufferedWriterWrite(&emitter.writer, r);
                var rv = resolveTempName(emitter, tc.result);
                bufferedWriterWrite(&emitter.writer, rv);
                var rs: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, rs);
            } else {
                var rv: []const u8 = "return;\n";
                bufferedWriterWrite(&emitter.writer, rv);
            }
        },
        .switch_br => |s| {
            if (tempIs64BitInt(emitter, s.cond) != @intCast(u8, 0)) {
                // A2/A: C89/OpenWatcom reject `switch` on a 64-bit controlling
                // expression. Lower to an if/else chain with the same goto
                // targets; the condition temp is materialized (see
                // `nestConsumerWired`) and its type drives exact literals.
                var cond_tid = getTempTypeByIndex(emitter, s.cond);
                var i: u32 = s.cases_start;
                var end = s.cases_start + s.cases_count;
                var first: u8 = @intCast(u8, 1);
                while (i < end) : (i += @intCast(u32, 1)) {
                    var c = emitter.switch_cases.items[@intCast(usize, i)];
                    if (first != @intCast(u8, 0)) {
                        var if_kw: []const u8 = "if (";
                        bufferedWriterWrite(&emitter.writer, if_kw);
                        first = @intCast(u8, 0);
                    } else {
                        var elif_kw: []const u8 = "else if (";
                        bufferedWriterWrite(&emitter.writer, elif_kw);
                    }
                    emitValueExpr(emitter, s.cond, @intCast(u32, 0));
                    var eq: []const u8 = " == ";
                    bufferedWriterWrite(&emitter.writer, eq);
                    writeSwitchCaseLabel(emitter, c.value, cond_tid);
                    var gotoa: []const u8 = ") goto z_bb_";
                    bufferedWriterWrite(&emitter.writer, gotoa);
                    var bb_buf: [10]u8 = undefined;
                    var bb_len = itoa_mod.itoa(c.target_bb, bb_buf[0..]);
                    var bb_start = @intCast(usize, @intCast(u32, bb_buf.len) - @intCast(u32, 1) - bb_len);
                    var bb_str = bb_buf[bb_start .. @intCast(usize, @intCast(u32, bb_buf.len) - @intCast(u32, 1))];
                    bufferedWriterWrite(&emitter.writer, bb_str);
                    var semi: []const u8 = ";\n";
                    bufferedWriterWrite(&emitter.writer, semi);
                }
                if (first != @intCast(u8, 0)) {
                    var goto_only: []const u8 = "goto z_bb_";
                    bufferedWriterWrite(&emitter.writer, goto_only);
                } else {
                    var else_kw: []const u8 = "else goto z_bb_";
                    bufferedWriterWrite(&emitter.writer, else_kw);
                }
                var def_buf: [10]u8 = undefined;
                var def_len = itoa_mod.itoa(s.else_bb, def_buf[0..]);
                var def_start = @intCast(usize, @intCast(u32, def_buf.len) - @intCast(u32, 1) - def_len);
                var def_str = def_buf[def_start .. @intCast(usize, @intCast(u32, def_buf.len) - @intCast(u32, 1))];
                bufferedWriterWrite(&emitter.writer, def_str);
                var semi2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, semi2);
            } else {
                var s1: []const u8 = "switch (";
                bufferedWriterWrite(&emitter.writer, s1);
                emitValueExpr(emitter, s.cond, @intCast(u32, 0));
                var s2: []const u8 = ") {\n";
                bufferedWriterWrite(&emitter.writer, s2);
                emitter.indent += @intCast(u32, 1);
                var cond_tid = getTempTypeByIndex(emitter, s.cond);
                var i: u32 = s.cases_start;
                var end = s.cases_start + s.cases_count;
                while (i < end) : (i += @intCast(u32, 1)) {
                    var c = emitter.switch_cases.items[@intCast(usize, i)];
                    var case_kw: []const u8 = "case ";
                    bufferedWriterWrite(&emitter.writer, case_kw);
                    writeSwitchCaseLabel(emitter, c.value, cond_tid);
                    var gotoa: []const u8 = ": goto z_bb_";
                    bufferedWriterWrite(&emitter.writer, gotoa);
                    var bb_buf: [10]u8 = undefined;
                    var bb_len = itoa_mod.itoa(c.target_bb, bb_buf[0..]);
                    var bb_start = @intCast(usize, @intCast(u32, bb_buf.len) - @intCast(u32, 1) - bb_len);
                    var bb_str = bb_buf[bb_start .. @intCast(usize, @intCast(u32, bb_buf.len) - @intCast(u32, 1))];
                    bufferedWriterWrite(&emitter.writer, bb_str);
                    var semi: []const u8 = ";\n";
                    bufferedWriterWrite(&emitter.writer, semi);
                }
                var default_kw: []const u8 = "default: goto z_bb_";
                bufferedWriterWrite(&emitter.writer, default_kw);
                var def_buf: [10]u8 = undefined;
                var def_len = itoa_mod.itoa(s.else_bb, def_buf[0..]);
                var def_start = @intCast(usize, @intCast(u32, def_buf.len) - @intCast(u32, 1) - def_len);
                var def_str = def_buf[def_start .. @intCast(usize, @intCast(u32, def_buf.len) - @intCast(u32, 1))];
                bufferedWriterWrite(&emitter.writer, def_str);
                var semi2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, semi2);
                emitter.indent -= @intCast(u32, 1);
                var close: []const u8 = "}\n";
                bufferedWriterWrite(&emitter.writer, close);
            }
        },
        .wrap_optional => |w| {
            var insta_w_m: []const u8 = "INSTA:optw\n"; pal.markerWrite(insta_w_m);
            var dst = resolveTempName(emitter, w.result);
            var src = resolveTempName(emitter, w.value);
            if (optionalPayloadIsVoid(emitter.registry, w.type_id) != @intCast(u8, 0)) {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var l1: []const u8 = ".has_value = 1;\n";
                bufferedWriterWrite(&emitter.writer, l1);
            } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var l1: []const u8 = ".has_value = 1;\n";
                bufferedWriterWrite(&emitter.writer, l1);
                if (optionalPayloadIsArray(emitter.registry, w.type_id) != @intCast(u8, 0)) {
                    var pay_tid = optionalPayloadType(emitter.registry, w.type_id);
                    var pay_dst_buf: [256]u8 = undefined;
                    var pay_dst = appendOptionalValueSuffix(pay_dst_buf[0..], dst);
                    var w_copy_form = arraySourceFormForTemp(emitter, pay_tid, w.value);
                    emitArrayValueCopy(emitter, pay_tid, pay_dst, src, w_copy_form);
                } else {
                    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                    writeOptionalValueField(&emitter.writer, dst);
                    var l2: []const u8 = " = ";
                    bufferedWriterWrite(&emitter.writer, l2);
                    bufferedWriterWrite(&emitter.writer, src);
                    var semi: []const u8 = ";\n";
                    bufferedWriterWrite(&emitter.writer, semi);
                }
            }
        },
        .int_cast => |c| {
            // A18: plain (unchecked) cast. All bound/sign decisions moved to
            // lowering; the checked form is the separate `int_cast_checked` op.
            var ctype = getCTypeName(emitter.registry, emitter.mangler, c.target);
            emitCastStmt(emitter, c.result, ctype, c.value, "");
        },
        .int_cast_checked => |c| {
            // A18: dumb map to the signed-aware runtime bound helper. The
            // op carries src/dst signedness+width, so no type inspection here.
            var dst = resolveTempName(emitter, c.result);
            var src = resolveTempName(emitter, c.value);
            var ctype = getCTypeName(emitter.registry, emitter.mangler, c.target);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, dst);
            var s1: []const u8 = " = (";
            bufferedWriterWrite(&emitter.writer, s1);
            bufferedWriterWrite(&emitter.writer, ctype);
            var s2: []const u8 = ")";
            bufferedWriterWrite(&emitter.writer, s2);
            if (c.dst_signed != @intCast(u8, 0)) { var fn_s: []const u8 = "zig_cast_checked_s("; bufferedWriterWrite(&emitter.writer, fn_s); } else { var fn_u: []const u8 = "zig_cast_checked_u("; bufferedWriterWrite(&emitter.writer, fn_u); }
            var ul: []const u8 = "(zu64)";
            bufferedWriterWrite(&emitter.writer, ul);
            bufferedWriterWrite(&emitter.writer, src);
            var cm: []const u8 = ", ";
            bufferedWriterWrite(&emitter.writer, cm);
            var su: []const u8 = "u, ";
            emitUintLiteral(emitter, @intCast(u32, c.src_width));
            bufferedWriterWrite(&emitter.writer, su);
            emitUintLiteral(emitter, @intCast(u32, c.src_signed));
            bufferedWriterWrite(&emitter.writer, su);
            emitUintLiteral(emitter, @intCast(u32, c.dst_width));
            var tr: []const u8 = "u);\n";
            bufferedWriterWrite(&emitter.writer, tr);
        },
        .width_wrap => |c| {
            // A18: arbitrary-width normalize. Byte-identical to the former
            // emitWidthWrapStmt; the op carries width/signedness so the emitter
            // only maps (no type inspection).
            var dst = resolveTempName(emitter, c.result);
            var src = resolveTempName(emitter, c.value);
            var ctype = getCTypeName(emitter.registry, emitter.mangler, c.result_type);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, dst);
            var eqs: []const u8 = " = (";
            bufferedWriterWrite(&emitter.writer, eqs);
            bufferedWriterWrite(&emitter.writer, ctype);
            if (c.is_signed != @intCast(u8, 0)) {
                var cp: []const u8 = ")(((";
                bufferedWriterWrite(&emitter.writer, cp);
            } else {
                var cp: []const u8 = ")(";
                bufferedWriterWrite(&emitter.writer, cp);
            }
            bufferedWriterWrite(&emitter.writer, src);
            var amp: []const u8 = " & ";
            bufferedWriterWrite(&emitter.writer, amp);
            writeWidthMaskString(&emitter.writer, @intCast(u32, c.width));
            if (c.is_signed != @intCast(u8, 0)) {
                var xor_s: []const u8 = ") ^ ";
                bufferedWriterWrite(&emitter.writer, xor_s);
                writeWidthSignBitString(&emitter.writer, @intCast(u32, c.width));
                var sub_s: []const u8 = ") - ";
                bufferedWriterWrite(&emitter.writer, sub_s);
                writeWidthSignBitString(&emitter.writer, @intCast(u32, c.width));
            }
            var end_s: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, end_s);
        },
        .int_to_float => |c| {
            var ctype = getCTypeName(emitter.registry, emitter.mangler, c.target);
            emitCastStmt(emitter, c.result, ctype, c.value, "");
        },
        .float_cast => |c| {
            var ctype = getCTypeName(emitter.registry, emitter.mangler, c.target);
            emitCastStmt(emitter, c.result, ctype, c.value, "");
        },
        .make_slice => |s| {
            var dst = resolveTempName(emitter, s.result);
            var ptr = resolveTempName(emitter, s.ptr);
            var len = resolveTempName(emitter, s.len);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, dst);
            var l1: []const u8 = ".ptr = ";
            bufferedWriterWrite(&emitter.writer, l1);
            // M2 T1C-F: explicit cast to the slice's element-pointer type —
            // a `const` source must not discard the qualifier silently.
            var ms_ct: []const u8 = "";
            if (s.type_id != @intCast(u32, 0) and @intCast(usize, s.type_id) < emitter.registry.types_len) {
                var ms_ty = emitter.registry.types_items[@intCast(usize, s.type_id)];
                if (ms_ty.kind == type_mod.TypeKind.slice_type) {
                    var ms_elem = emitter.registry.slice_items[@intCast(usize, ms_ty.payload_idx)].elem;
                    ms_ct = getCTypeName(emitter.registry, emitter.mangler, ms_elem);
                }
            }
            if (ms_ct.len != @intCast(usize, 0)) {
                var msc0: []const u8 = "(";
                bufferedWriterWrite(&emitter.writer, msc0);
                bufferedWriterWrite(&emitter.writer, ms_ct);
                var msc1: []const u8 = "*)";
                bufferedWriterWrite(&emitter.writer, msc1);
            }
            bufferedWriterWrite(&emitter.writer, ptr);
            var semi1: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, semi1);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, dst);
            var l2: []const u8 = ".len = ";
            bufferedWriterWrite(&emitter.writer, l2);
            bufferedWriterWrite(&emitter.writer, len);
            var semi2: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, semi2);
        },
        .print_str => |p| {
            var str = interner_mod.stringInternerGet(emitter.interner, p.string_id);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var s1: []const u8 = "std_print(";
            bufferedWriterWrite(&emitter.writer, s1);
            emitCStringLiteral(&emitter.writer, str);
            var s2: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, s2);
        },
        .print_val => |p| {
            var ty = emitter.registry.types_items[@intCast(usize, p.type_id)];
            var route = printValueRoute(ty.kind);
            if (route == kPrintRoutePtr) {
                // Task 6: pointer / fn-pointer `{}` -> Zig's `T@hex` / pointee
                // delegation route (top-level depth = kPrintAggMaxDepth).
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                emitPtrValuePrint(emitter, p.type_id, @intCast(u8, 1), p.value, "", @intCast(u8, 1));
            } else if (route == kPrintRouteAgg) {
                // Task 4: aggregate/tuple `{}` -> the generated per-type printer
                // (`z98_print<Kind>_<tid>(value, depth)`; depth starts at Zig's
                // std.fmt.default_max_depth).
                var pname = aggPrinterName(emitter, p.type_id);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, pname);
                var alp: []const u8 = "(";
                bufferedWriterWrite(&emitter.writer, alp);
                emitValueExpr(emitter, p.value, @intCast(u32, 0));
                bufferedWriterWrite(&emitter.writer, ", ");
                var adb: [16]u8 = undefined;
                var adl = itoa_mod.itoa(kPrintAggMaxDepth, adb[0..]);
                var ads: usize = @intCast(usize, 15) - @intCast(usize, adl);
                bufferedWriterWrite(&emitter.writer, adb[ads..@intCast(usize, 15)]);
                var arp: []const u8 = ");\n";
                bufferedWriterWrite(&emitter.writer, arp);
            } else if (route == kPrintRouteName and p.implicit != @intCast(u8, 0)) {
                // Task 5: bare `{}` on an enum -> `.member`; on an error set ->
                // `error.Name`, through the generated name-table printer. An
                // explicit `{d}`/`{x}` on an enum stays on the numeric route.
                var pname = namePrinterName(emitter, p.type_id);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, pname);
                var lnp: []const u8 = "(";
                bufferedWriterWrite(&emitter.writer, lnp);
                emitValueExpr(emitter, p.value, @intCast(u32, 0));
                var rnp: []const u8 = ");\n";
                bufferedWriterWrite(&emitter.writer, rnp);
            } else if ((ty.kind == TypeKind.f32_type or ty.kind == TypeKind.f64_type) and p.fmt == @intCast(u8, 'x')) {
                // Task 6: float `{x}` -> the generated C89 hex-float helper
                // (Zig's `0x1.8p0` form; the helper is rooted + emitted by
                // collectPrintRoots/emitGeneratedPrinters).
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                if (ty.kind == TypeKind.f32_type) {
                    bufferedWriterWrite(&emitter.writer, "z98_printFloatHex32(");
                } else {
                    bufferedWriterWrite(&emitter.writer, "z98_printFloatHex64(");
                }
                emitValueExpr(emitter, p.value, @intCast(u32, 0));
                bufferedWriterWrite(&emitter.writer, ");\n");
            } else {
                var val = resolveTempName(emitter, p.value);
                var route_tid: u32 = p.type_id;
                if (factCarrierOfTemp(emitter, p.value)) |fc| { route_tid = fc; }
                var fn_name = getPrintFnName(emitter, route_tid, p.fmt);
                var is_slice: u8 = if (ty.kind == TypeKind.slice_type) @intCast(u8, 1) else @intCast(u8, 0);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, fn_name);
                var lp: []const u8 = "(";
                bufferedWriterWrite(&emitter.writer, lp);
                if (is_slice != @intCast(u8, 0)) {
                    bufferedWriterWrite(&emitter.writer, val);
                } else {
                    emitValueExpr(emitter, p.value, @intCast(u32, 0));
                }
                if (is_slice != @intCast(u8, 0)) {
                    var dot1: []const u8 = ".ptr, ";
                    bufferedWriterWrite(&emitter.writer, dot1);
                    bufferedWriterWrite(&emitter.writer, val);
                    var dot2: []const u8 = ".len";
                    bufferedWriterWrite(&emitter.writer, dot2);
                }
                var rp: []const u8 = ");\n";
                bufferedWriterWrite(&emitter.writer, rp);
            }
        },
        .builtin_put_char => |bpc| {
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var bpc1: []const u8 = "pal_putchar(";
            bufferedWriterWrite(&emitter.writer, bpc1);
            var bpc_v = resolveTempName(emitter, bpc.value);
            bufferedWriterWrite(&emitter.writer, bpc_v);
            var bpc2: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, bpc2);
        },
        .builtin_stdout_write => |bsow| {
            emitPalWriteCall(emitter, bsow.ptr, bsow.len, @intCast(u8, 1));
        },
        .builtin_stderr_write => |bsew| {
            emitPalWriteCall(emitter, bsew.ptr, bsew.len, @intCast(u8, 0));
        },
        .builtin_get_char => |bgc| {
            var bgc_res = resolveTempName(emitter, bgc.result);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            if (dceTempIsDead(emitter, bgc.result)) {
                var vp: []const u8 = "(void)pal_getchar();\n";
                bufferedWriterWrite(&emitter.writer, vp);
            } else {
            bufferedWriterWrite(&emitter.writer, bgc_res);
            var bgc1: []const u8 = " = pal_getchar();\n";
            bufferedWriterWrite(&emitter.writer, bgc1);
            }
        },
        .builtin_exit => |bex| {
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var bex1: []const u8 = "exit(";
            bufferedWriterWrite(&emitter.writer, bex1);
            var bex_v = resolveTempName(emitter, bex.value);
            bufferedWriterWrite(&emitter.writer, bex_v);
            var bex2: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, bex2);
        },
        .builtin_sleep_ms => |bsm| {
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var bsm0: []const u8 = "#ifdef _WIN32\n";
            bufferedWriterWrite(&emitter.writer, bsm0);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var bsm1: []const u8 = "Sleep(";
            bufferedWriterWrite(&emitter.writer, bsm1);
            var bsm_v = resolveTempName(emitter, bsm.value);
            bufferedWriterWrite(&emitter.writer, bsm_v);
            var bsm2: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, bsm2);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var bsm3: []const u8 = "#else\n";
            bufferedWriterWrite(&emitter.writer, bsm3);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var bsm4: []const u8 = "usleep(";
            bufferedWriterWrite(&emitter.writer, bsm4);
            bufferedWriterWrite(&emitter.writer, bsm_v);
            var bsm5: []const u8 = " * 1000);\n";
            bufferedWriterWrite(&emitter.writer, bsm5);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var bsm6: []const u8 = "#endif\n";
            bufferedWriterWrite(&emitter.writer, bsm6);
        },
        .builtin_console_clear => {
            emitConsoleClear(emitter);
        },
        .builtin_console_gotoxy => |bcg| {
            emitConsoleGotoxy(emitter, bcg.x, bcg.y);
        },
        .builtin_console_set_color => |bcc| {
            emitConsoleSetColor(emitter, bcc.fg, bcc.bg);
        },
        .ptr_cast => |pc| {
            var ctype = getCTypeName(emitter.registry, emitter.mangler, pc.target);
            var pc_mid: []const u8 = "";
            if (castNeedsIntBridge(emitter, pc.target, hoistedTypeOf(emitter, pc.value))) { pc_mid = "(unsigned int)"; }
            emitCastStmt(emitter, pc.result, ctype, pc.value, pc_mid);
        },
        .check_error => |e| {
            var dst = resolveTempName(emitter, e.result);
            var src = resolveTempName(emitter, e.value);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, dst);
            var s1: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, s1);
            bufferedWriterWrite(&emitter.writer, src);
            var s2: []const u8 = ".is_error;\n";
            bufferedWriterWrite(&emitter.writer, s2);
        },
        .unwrap_error_payload => |e| {
            var insta_p_m: []const u8 = "INSTA:eup\n"; pal.markerWrite(insta_p_m);
            var dst = resolveTempName(emitter, e.result);
            var src = resolveTempName(emitter, e.value);
            var eup_pay_void = tempPayloadIsVoid(emitter, e.value, @intCast(u8, 1));
            if (eup_pay_void == @intCast(u8, 0)) {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var s1: []const u8 = " = ";
                bufferedWriterWrite(&emitter.writer, s1);
                writeEuPayloadField(&emitter.writer, src);
                var s2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, s2);
            }
        },
        .unwrap_error_code => |e| {
            var insta_c_m: []const u8 = "INSTA:euc\n"; pal.markerWrite(insta_c_m);
            var dst = resolveTempName(emitter, e.result);
            var src = resolveTempName(emitter, e.value);
            var euc_pay_void = tempPayloadIsVoid(emitter, e.value, @intCast(u8, 1));
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, dst);
            var s1: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, s1);
            if (euc_pay_void != @intCast(u8, 0)) {
                bufferedWriterWrite(&emitter.writer, src);
                var s2: []const u8 = ".err;\n";
                bufferedWriterWrite(&emitter.writer, s2);
            } else {
                writeEuErrField(&emitter.writer, src);
                var s2: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, s2);
            }
        },
        .wrap_error_ok => |w| {
            var dst = resolveTempName(emitter, w.result);
            var src = resolveTempName(emitter, w.value);
            if (errorUnionPayloadIsVoid(emitter.registry, w.type_id) != @intCast(u8, 0)) {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var l1: []const u8 = ".err = 0;\n";
                bufferedWriterWrite(&emitter.writer, l1);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var l2: []const u8 = ".is_error = 0;\n";
                bufferedWriterWrite(&emitter.writer, l2);
            } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                writeEuPayloadField(&emitter.writer, dst);
                var l1: []const u8 = " = ";
                bufferedWriterWrite(&emitter.writer, l1);
                bufferedWriterWrite(&emitter.writer, src);
                var semi1: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, semi1);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var l2: []const u8 = ".is_error = 0;\n";
                bufferedWriterWrite(&emitter.writer, l2);
            }
        },
        .wrap_error_err => |w| {
            var dst = resolveTempName(emitter, w.result);
            var src = resolveTempName(emitter, w.value);
            if (errorUnionPayloadIsVoid(emitter.registry, w.type_id) != @intCast(u8, 0)) {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var l1: []const u8 = ".err = ";
                bufferedWriterWrite(&emitter.writer, l1);
                bufferedWriterWrite(&emitter.writer, src);
                var semi1: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, semi1);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var l2: []const u8 = ".is_error = 1;\n";
                bufferedWriterWrite(&emitter.writer, l2);
            } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                writeEuErrField(&emitter.writer, dst);
                var l1: []const u8 = " = ";
                bufferedWriterWrite(&emitter.writer, l1);
                bufferedWriterWrite(&emitter.writer, src);
                var semi1: []const u8 = ";\n";
                bufferedWriterWrite(&emitter.writer, semi1);
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var l2: []const u8 = ".is_error = 1;\n";
                bufferedWriterWrite(&emitter.writer, l2);
            }
        },
        .check_optional => |e| {
            var gapc_coe: []const u8 = "GAPC:coe\n"; pal.markerWrite(gapc_coe);
            var dst = resolveTempName(emitter, e.result);
            var src = resolveTempName(emitter, e.value);
            var gapc_cos: []const u8 = "GAPC:cos"; pal.markerWriteInt(gapc_cos, e.value);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, dst);
            var s1: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, s1);
            bufferedWriterWrite(&emitter.writer, src);
            var s2: []const u8 = ".has_value;\n";
            bufferedWriterWrite(&emitter.writer, s2);
        },
        .unwrap_optional => |e| {
            var insta_ou_m: []const u8 = "INSTA:optu\n"; pal.markerWrite(insta_ou_m);
            var dst = resolveTempName(emitter, e.result);
            var src = resolveTempName(emitter, e.value);
            var uo_pay_void = tempPayloadIsVoid(emitter, e.value, @intCast(u8, 0));
            if (uo_pay_void == @intCast(u8, 0)) {
                if (tempTypeIsArray(emitter, e.result) != @intCast(u8, 0)) {
                    var uo_tid = getTempTypeByIndex(emitter, e.result);
                    var uo_src_buf: [256]u8 = undefined;
                    var uo_src = appendOptionalValueSuffix(uo_src_buf[0..], src);
                    emitArrayValueCopy(emitter, uo_tid, dst, uo_src, .stored);
                } else {
                    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                    bufferedWriterWrite(&emitter.writer, dst);
                    var s1: []const u8 = " = ";
                    bufferedWriterWrite(&emitter.writer, s1);
                    writeOptionalValueField(&emitter.writer, src);
                    var s2: []const u8 = ";\n";
                    bufferedWriterWrite(&emitter.writer, s2);
                }
            }
        },
        .unwrap_optional_checked => |e| {
            var dst = resolveTempName(emitter, e.result);
            var src = resolveTempName(emitter, e.value);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var uoc_g1: []const u8 = "if (!(";
            bufferedWriterWrite(&emitter.writer, uoc_g1);
            bufferedWriterWrite(&emitter.writer, src);
            var uoc_g2: []const u8 = ".has_value)) { pal_trap(); }\n";
            bufferedWriterWrite(&emitter.writer, uoc_g2);
            if (tempTypeIsArray(emitter, e.result) != @intCast(u8, 0)) {
                var uoc_tid = getTempTypeByIndex(emitter, e.result);
                var uoc_src_buf: [256]u8 = undefined;
                var uoc_src = appendOptionalValueSuffix(uoc_src_buf[0..], src);
                emitArrayValueCopy(emitter, uoc_tid, dst, uoc_src, .stored);
            } else {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                bufferedWriterWrite(&emitter.writer, dst);
                var uoc_s1: []const u8 = " = ";
                bufferedWriterWrite(&emitter.writer, uoc_s1);
                bufferedWriterWrite(&emitter.writer, src);
                var uoc_s2: []const u8 = ".value;\n";
                bufferedWriterWrite(&emitter.writer, uoc_s2);
            }
        },
        .unwrap_optional_abi => |e| {
            var dst = resolveTempName(emitter, e.result);
            var src = resolveTempName(emitter, e.value);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            bufferedWriterWrite(&emitter.writer, dst);
            var s0: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, s0);
            bufferedWriterWrite(&emitter.writer, src);
            var s1: []const u8 = ".has_value ? ";
            bufferedWriterWrite(&emitter.writer, s1);
            bufferedWriterWrite(&emitter.writer, src);
            var s2: []const u8 = ".value : NULL;\n";
            bufferedWriterWrite(&emitter.writer, s2);
        },
        .int_to_ptr => |c| {
            var ctype = getCTypeName(emitter.registry, emitter.mangler, c.target);
            emitCastStmt(emitter, c.result, ctype, c.value, "(unsigned int)");
        },
        .ptr_to_int => |c| {
            var dst_type = getCTypeName(emitter.registry, emitter.mangler, type_mod.TYPE_USIZE);
            emitCastStmt(emitter, c.result, dst_type, c.value, "");
        },
        .func_ref => |fr| {
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var fr_result = resolveTempName(emitter, fr.result);
            bufferedWriterWrite(&emitter.writer, fr_result);
            var fr_eq: []const u8 = " = ";
            bufferedWriterWrite(&emitter.writer, fr_eq);
            var fr_tid = tempFnTypeId(emitter, fr.result);
            var fr_is_extern: u8 = @intCast(u8, 0);
            var fr_is_stdcall: u8 = @intCast(u8, 0);
            if (fr_tid != @intCast(u32, 0xFFFFFFFF)) {
                var fr_ty = emitter.registry.types_items[@intCast(usize, fr_tid)];
                if (fr_ty.kind == TypeKind.fn_type) {
                    var fr_fp = emitter.registry.fn_items[@intCast(usize, fr_ty.payload_idx)];
                    fr_is_extern = fr_fp.is_extern;
                    fr_is_stdcall = fr_fp.flags_packed & type_mod.FN_FLAG_STDCALL;
                }
            }
            var fr_name: []const u8 = undefined;
            if (fr_is_extern != @intCast(u8, 0) and (fr_is_stdcall != @intCast(u8, 0) or funcRefHasExternDefinition(emitter, fr.name_id))) {
                fr_name = interner_mod.stringInternerGet(emitter.interner, fr.name_id);
            } else {
                var fr_mangled = nm_mod.nameManglerMangle(emitter.mangler, fr.name_id, @intCast(u8, 0), fr.module_id);
                fr_name = interner_mod.stringInternerGet(emitter.interner, fr_mangled);
            }
            emitCalleeExpr(emitter, fr_tid, fr_name, emitter.current_fn.module_id, @intCast(u8, 0));
            var fr_semi: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, fr_semi);
        },
        .va_start => |vs| {
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var vs0: []const u8 = "va_start(";
            bufferedWriterWrite(&emitter.writer, vs0);
            var vs_vl = resolveTempName(emitter, vs.va_list_temp);
            bufferedWriterWrite(&emitter.writer, vs_vl);
            var vs_c: []const u8 = ", ";
            bufferedWriterWrite(&emitter.writer, vs_c);
            var vs_lp = resolveTempName(emitter, vs.last_param_temp);
            bufferedWriterWrite(&emitter.writer, vs_lp);
            var vs_e: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, vs_e);
        },
        .va_arg => |va| {
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var va_vl = resolveTempName(emitter, va.va_list_temp);
            if (dceTempIsDead(emitter, va.result)) {
                var vp: []const u8 = "(void)va_arg(";
                bufferedWriterWrite(&emitter.writer, vp);
                bufferedWriterWrite(&emitter.writer, va_vl);
                var va_c2: []const u8 = ", ";
                bufferedWriterWrite(&emitter.writer, va_c2);
                var va_ct2 = getCTypeName(emitter.registry, emitter.mangler, va.type_id);
                bufferedWriterWrite(&emitter.writer, va_ct2);
                var va_e2: []const u8 = ");\n";
                bufferedWriterWrite(&emitter.writer, va_e2);
            } else {
            var va_res = resolveTempName(emitter, va.result);
            bufferedWriterWrite(&emitter.writer, va_res);
            var va_eq: []const u8 = " = va_arg(";
            bufferedWriterWrite(&emitter.writer, va_eq);
            bufferedWriterWrite(&emitter.writer, va_vl);
            var va_c: []const u8 = ", ";
            bufferedWriterWrite(&emitter.writer, va_c);
            var va_ct = getCTypeName(emitter.registry, emitter.mangler, va.type_id);
            bufferedWriterWrite(&emitter.writer, va_ct);
            var va_e: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, va_e);
            }
        },
        .va_end => |ve| {
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var ve0: []const u8 = "va_end(";
            bufferedWriterWrite(&emitter.writer, ve0);
            var ve_vl = resolveTempName(emitter, ve.va_list_temp);
            bufferedWriterWrite(&emitter.writer, ve_vl);
            var ve_e: []const u8 = ");\n";
            bufferedWriterWrite(&emitter.writer, ve_e);
        },
        .load_bitfield => |lb| {
            var base = resolveTempName(emitter, lb.base);
            var result = resolveTempName(emitter, lb.result);
            var is_ptr = emitterTempIsPackedStructPtr(emitter, lb.base);
            var sgn: u8 = @intCast(u8, 0);
            var rty = getTempTypeByIndex(emitter, lb.result);
            if (rty != @intCast(u32, 0xFFFFFFFF) and rty != type_mod.TYPE_VOID) {
                if (type_mod.typeRegistryIntIsSigned(emitter.registry, rty)) { sgn = @intCast(u8, 1); }
            }
            emitPackedLoadBitfield(emitter, result, base, is_ptr, lb.bit_offset, lb.bit_width, sgn);
        },
        .store_bitfield => |sb| {
            var base = resolveTempName(emitter, sb.base);
            var val = resolveTempName(emitter, sb.value);
            var is_ptr = emitterTempIsPackedStructPtr(emitter, sb.base);
            emitPackedStoreBitfield(emitter, base, is_ptr, sb.bit_offset, sb.bit_width, val);
        },
        else => {},
    }
}

fn dceTempIsDead(emitter: *C89Emitter, temp_id: u32) bool {
    if (temp_id >= emitter.d4_max_temp) { return false; }
    var p = emitter.d4_t2p[@intCast(usize, temp_id)];
    if (p == @intCast(u32, 0xFFFFFFFF)) { return false; }
    return emitter.d4_dead[@intCast(usize, p)] == @intCast(u8, 1);
}

fn dceMarkReadPos(max_temp: u32, tid_to_pos: [*]u32, read_count: [*]u32, t: u32) void {
    if (t < max_temp) {
        var p = tid_to_pos[@intCast(usize, t)];
        if (p != @intCast(u32, 0xFFFFFFFF)) {
            read_count[@intCast(usize, p)] += @intCast(u32, 1);
        }
    }
}

fn dceReleaseReadPos(max_temp: u32, tid_to_pos: [*]u32, read_count: [*]u32, t: u32) void {
    if (t < max_temp) {
        var p = tid_to_pos[@intCast(usize, t)];
        if (p != @intCast(u32, 0xFFFFFFFF)) {
            if (read_count[@intCast(usize, p)] > @intCast(u32, 0)) {
                read_count[@intCast(usize, p)] -= @intCast(u32, 1);
            }
        }
    }
}

fn dceProtectPos(max_temp: u32, tid_to_pos: [*]u32, protected_arr: [*]u8, t: u32) void {
    if (t < max_temp) {
        var p = tid_to_pos[@intCast(usize, t)];
        if (p != @intCast(u32, 0xFFFFFFFF)) {
            protected_arr[@intCast(usize, p)] = @intCast(u8, 1);
        }
    }
}

fn dceNoDeclPos(max_temp: u32, tid_to_pos: [*]u32, no_decl_arr: [*]u8, t: u32) void {
    if (t < max_temp) {
        var p = tid_to_pos[@intCast(usize, t)];
        if (p != @intCast(u32, 0xFFFFFFFF)) {
            no_decl_arr[@intCast(usize, p)] = @intCast(u8, 1);
        }
    }
}

// P6: the field's recorded type id decides the array/packed-copy shape (the
// old `fe_items`-by-ordinal re-resolution is gone).
fn dceFieldIsArray(registry: *TypeRegistry, field_type_id: u32) bool {
    if (field_type_id == @intCast(u32, 0) or field_type_id == @intCast(u32, 0xFFFFFFFF)) return false;
    if (@intCast(usize, field_type_id) >= registry.types_len) return false;
    var fty = registry.types_items[@intCast(usize, field_type_id)];
    if (fty.kind == type_mod.TypeKind.array_type) { return true; }

    return false;
}

fn dceTempIsArray(emitter: *C89Emitter, temp: u32) bool {
    var ty = hoistedTypeOfInFn(emitter, temp);
    if (ty != @intCast(u32, 0)) {
        var bty = emitter.registry.types_items[@intCast(usize, ty)];
        if (bty.kind == type_mod.TypeKind.array_type) { return true; }
        if (bty.kind == type_mod.TypeKind.struct_type and (bty.flags & @intCast(u8, 0x10)) != @intCast(u8, 0)) { return true; }
    }
    return false;
}

// P9: the alias class is `load_global`-derived (lowering-recorded fact). The
// async frame-save set never contains these temps (async_frame_layout.zig
// `asyncTempIsGlobalAlias`) — here they only lose their C declaration, spelled
// by the global's name via `temp_global_map` (F3).
fn dceMarkLoadGlobalAliases(lir_fn: *LirFunction, max_temp: u32, tid_to_pos: [*]u32, no_decl_arr: [*]u8) void {
    var bb_idx: usize = @intCast(usize, 0);
    while (bb_idx < lir_fn.blocks.len) : (bb_idx += @intCast(usize, 1)) {
        var bb = &lir_fn.blocks.items[bb_idx];
        var ii: usize = @intCast(usize, 0);
        while (ii < bb.insts.len) : (ii += @intCast(usize, 1)) {
            var inst = bb.insts.items[ii];
            switch (inst) {
                .load_global => |lg| { dceNoDeclPos(max_temp, tid_to_pos, no_decl_arr, lg.result); },
                .load_bitfield => |lb| {},
                .store_bitfield => |sb| {},
                else => {},
            }
        }
    }
}

fn dceBaseEscapes(emitter: *C89Emitter, max_temp: u32, tid_to_pos: [*]u32, no_decl_arr: [*]u8, temp: u32) bool {
    if (!dceTempIsArray(emitter, temp)) { return true; }
    if (temp < max_temp) {
        var p = tid_to_pos[@intCast(usize, temp)];
        if (p != @intCast(u32, 0xFFFFFFFF)) {
            if (no_decl_arr[@intCast(usize, p)] != @intCast(u8, 0)) { return true; }
        }
    }
    return false;
}

fn dceMarkAllReads(lir_fn: *LirFunction, max_temp: u32, tid_to_pos: [*]u32, read_count: [*]u32, protected_arr: [*]u8, no_decl_arr: [*]u8, emitter: *C89Emitter) void {
    var bb_idx: usize = @intCast(usize, 0);
    while (bb_idx < lir_fn.blocks.len) : (bb_idx += @intCast(usize, 1)) {
        var bb = &lir_fn.blocks.items[bb_idx];
        var ii: usize = @intCast(usize, 0);
        while (ii < bb.insts.len) : (ii += @intCast(usize, 1)) {
            var inst = bb.insts.items[ii];
            switch (inst) {
                .assign => |a| { dceMarkReadPos(max_temp, tid_to_pos, read_count, a.src); },
                .assign_field => |a| { dceMarkReadPos(max_temp, tid_to_pos, read_count, a.base); dceMarkReadPos(max_temp, tid_to_pos, read_count, a.src); },
                .assign_index => |a| { if (dceBaseEscapes(emitter, max_temp, tid_to_pos, no_decl_arr, a.base)) { dceMarkReadPos(max_temp, tid_to_pos, read_count, a.base); } dceMarkReadPos(max_temp, tid_to_pos, read_count, a.index); dceMarkReadPos(max_temp, tid_to_pos, read_count, a.src); },
                .branch => |b| { dceMarkReadPos(max_temp, tid_to_pos, read_count, b.cond); },
                .switch_br => |s| { dceMarkReadPos(max_temp, tid_to_pos, read_count, s.cond); },
                .ret => |v| { dceMarkReadPos(max_temp, tid_to_pos, read_count, v); },
                .binary => |b| { dceMarkReadPos(max_temp, tid_to_pos, read_count, b.lhs); dceMarkReadPos(max_temp, tid_to_pos, read_count, b.rhs); },
                .unary => |u| { dceMarkReadPos(max_temp, tid_to_pos, read_count, u.operand); },
                .add_with_overflow => |o| { dceMarkReadPos(max_temp, tid_to_pos, read_count, o.lhs); dceMarkReadPos(max_temp, tid_to_pos, read_count, o.rhs); },
                .sub_with_overflow => |o| { dceMarkReadPos(max_temp, tid_to_pos, read_count, o.lhs); dceMarkReadPos(max_temp, tid_to_pos, read_count, o.rhs); },
                .mul_with_overflow => |o| { dceMarkReadPos(max_temp, tid_to_pos, read_count, o.lhs); dceMarkReadPos(max_temp, tid_to_pos, read_count, o.rhs); },
                .shl_with_overflow => |o| { dceMarkReadPos(max_temp, tid_to_pos, read_count, o.lhs); dceMarkReadPos(max_temp, tid_to_pos, read_count, o.rhs); },
                .neg_with_overflow => |o| { dceMarkReadPos(max_temp, tid_to_pos, read_count, o.value); },
                .overflow_flag => |o| { dceMarkReadPos(max_temp, tid_to_pos, read_count, o.lhs); dceMarkReadPos(max_temp, tid_to_pos, read_count, o.rhs); },
                .call => |c| {
                    dceMarkReadPos(max_temp, tid_to_pos, read_count, c.callee);
                    var ai: u32 = @intCast(u32, 0);
                    while (ai < c.args_count) : (ai += @intCast(u32, 1)) { dceMarkReadPos(max_temp, tid_to_pos, read_count, c.args_start + ai); }
                    var call_ret = tempCalleeFnReturnType(emitter, c.callee);
                    if (typeIsPlainArray(emitter.registry, call_ret)) { dceProtectPos(max_temp, tid_to_pos, protected_arr, c.result); }
                },
                .load_field => |lf| { dceMarkReadPos(max_temp, tid_to_pos, read_count, lf.base); },
                .load_bitfield => |lb| { dceMarkReadPos(max_temp, tid_to_pos, read_count, lb.base); },
                .store_field => |sf| { dceMarkReadPos(max_temp, tid_to_pos, read_count, sf.base); dceMarkReadPos(max_temp, tid_to_pos, read_count, sf.value); },
                .store_bitfield => |sb| { dceMarkReadPos(max_temp, tid_to_pos, read_count, sb.base); dceMarkReadPos(max_temp, tid_to_pos, read_count, sb.value); },
                .load_index => |li| { dceMarkReadPos(max_temp, tid_to_pos, read_count, li.base); dceMarkReadPos(max_temp, tid_to_pos, read_count, li.index); },
                .load => |l| { dceMarkReadPos(max_temp, tid_to_pos, read_count, l.ptr); },
                .store => |st| { dceMarkReadPos(max_temp, tid_to_pos, read_count, st.ptr); dceMarkReadPos(max_temp, tid_to_pos, read_count, st.value); },
                .addr_of => |a| { dceMarkReadPos(max_temp, tid_to_pos, read_count, a.operand); },
                .addr_of_field => |a| { dceMarkReadPos(max_temp, tid_to_pos, read_count, a.base); },
                .wrap_optional => |w| { dceMarkReadPos(max_temp, tid_to_pos, read_count, w.value); },
                .call_direct => |c_slot| {
                    var c = lir_mod.lirSideGetCallDirect(lir_fn, c_slot);
                    var ai: u32 = @intCast(u32, 0);
                    while (ai < c.args_count) : (ai += @intCast(u32, 1)) { dceMarkReadPos(max_temp, tid_to_pos, read_count, c.args_start + ai); }
                    if (hiddenResultEligible(emitter, c.return_type, c.is_extern, @intCast(u8, 0))) { dceProtectPos(max_temp, tid_to_pos, protected_arr, c.result); }
                },
                .va_start => |vs| { dceMarkReadPos(max_temp, tid_to_pos, read_count, vs.last_param_temp); },
                .va_arg => |va| { dceMarkReadPos(max_temp, tid_to_pos, read_count, va.va_list_temp); },
                .va_end => |ve| { dceMarkReadPos(max_temp, tid_to_pos, read_count, ve.va_list_temp); },
                .tail_call => |tc_slot| {
                    var tc = lir_mod.lirSideGetTailCall(lir_fn, tc_slot);
                    if (tc.is_indirect != @intCast(u8, 0)) { dceMarkReadPos(max_temp, tid_to_pos, read_count, tc.callee); }
                    var ai: u32 = @intCast(u32, 0);
                    while (ai < tc.args_count) : (ai += @intCast(u32, 1)) { dceMarkReadPos(max_temp, tid_to_pos, read_count, tc.args_start + ai); }
                    if (!tailCallForwardsHiddenResult(emitter, lir_fn, tc)) { dceProtectPos(max_temp, tid_to_pos, protected_arr, tc.result); }
                },
                .unwrap_optional => |u| { dceMarkReadPos(max_temp, tid_to_pos, read_count, u.value); },
                .unwrap_optional_checked => |u| { dceMarkReadPos(max_temp, tid_to_pos, read_count, u.value); },
                .unwrap_optional_abi => |u| { dceMarkReadPos(max_temp, tid_to_pos, read_count, u.value); },
                .check_optional => |c| { dceMarkReadPos(max_temp, tid_to_pos, read_count, c.value); },
                .check_trap => |ct| { dceMarkReadPos(max_temp, tid_to_pos, read_count, ct.cond); },
                .wrap_error_ok => |w| { dceMarkReadPos(max_temp, tid_to_pos, read_count, w.value); },
                .wrap_error_err => |w| { dceMarkReadPos(max_temp, tid_to_pos, read_count, w.value); },
                .unwrap_error_payload => |u| { dceMarkReadPos(max_temp, tid_to_pos, read_count, u.value); },
                .unwrap_error_code => |u| { dceMarkReadPos(max_temp, tid_to_pos, read_count, u.value); },
                .check_error => |c| { dceMarkReadPos(max_temp, tid_to_pos, read_count, c.value); },
                .make_slice => |ms| { dceMarkReadPos(max_temp, tid_to_pos, read_count, ms.ptr); dceMarkReadPos(max_temp, tid_to_pos, read_count, ms.len); },
                .int_cast => |ic| { dceMarkReadPos(max_temp, tid_to_pos, read_count, ic.value); },
                .int_cast_checked => |ic| { dceMarkReadPos(max_temp, tid_to_pos, read_count, ic.value); },
                .width_wrap => |ww| { dceMarkReadPos(max_temp, tid_to_pos, read_count, ww.value); },
                .float_cast => |fc| { dceMarkReadPos(max_temp, tid_to_pos, read_count, fc.value); },
                .ptr_cast => |pc| { dceMarkReadPos(max_temp, tid_to_pos, read_count, pc.value); },
                .int_to_float => |itf| { dceMarkReadPos(max_temp, tid_to_pos, read_count, itf.value); },
                .ptr_to_int => |pti| { dceMarkReadPos(max_temp, tid_to_pos, read_count, pti.value); },
                .int_to_ptr => |itp| { dceMarkReadPos(max_temp, tid_to_pos, read_count, itp.value); },
                .store_local => |sl| { dceMarkReadPos(max_temp, tid_to_pos, read_count, sl.value); },
                .store_global => |sg| { dceMarkReadPos(max_temp, tid_to_pos, read_count, sg.value); },
                .print_val => |pv| { dceMarkReadPos(max_temp, tid_to_pos, read_count, pv.value); },
                .builtin_put_char => |bpc| { dceMarkReadPos(max_temp, tid_to_pos, read_count, bpc.value); },
                .builtin_stdout_write => |b| { dceMarkReadPos(max_temp, tid_to_pos, read_count, b.ptr); dceMarkReadPos(max_temp, tid_to_pos, read_count, b.len); },
                .builtin_stderr_write => |b| { dceMarkReadPos(max_temp, tid_to_pos, read_count, b.ptr); dceMarkReadPos(max_temp, tid_to_pos, read_count, b.len); },
                .builtin_get_char => |bgc| { },
                .builtin_exit => |be| { dceMarkReadPos(max_temp, tid_to_pos, read_count, be.value); },
                .builtin_sleep_ms => |bsm| { dceMarkReadPos(max_temp, tid_to_pos, read_count, bsm.value); },
                .builtin_console_gotoxy => |bcg| { dceMarkReadPos(max_temp, tid_to_pos, read_count, bcg.x); dceMarkReadPos(max_temp, tid_to_pos, read_count, bcg.y); },
                .builtin_console_set_color => |bcc| { dceMarkReadPos(max_temp, tid_to_pos, read_count, bcc.fg); dceMarkReadPos(max_temp, tid_to_pos, read_count, bcc.bg); },
                .load_global => |lg| { dceNoDeclPos(max_temp, tid_to_pos, no_decl_arr, lg.result); },
                else => {},
            }
        }
    }
}

fn dceMarkAllWritten(lir_fn: *LirFunction, max_temp: u32, tid_to_pos: [*]u32, written_arr: [*]u8) void {
    var bi: usize = @intCast(usize, 0);
    while (bi < lir_fn.blocks.len) : (bi += @intCast(usize, 1)) {
        var bb = &lir_fn.blocks.items[bi];
        var ii: usize = @intCast(usize, 0);
        while (ii < bb.insts.len) : (ii += @intCast(usize, 1)) {
            var inst = bb.insts.items[ii];
            switch (inst) {
                .set_optional_null => {},
                else => {
                    var rp = dceResultPos(max_temp, tid_to_pos, inst);
                    if (rp != @intCast(u32, 0xFFFFFFFF)) {
                        written_arr[@intCast(usize, rp)] = @intCast(u8, 1);
                    }
                },
            }
        }
    }
}

fn dceResultPos(max_temp: u32, tid_to_pos: [*]u32, inst: lir_mod.LirInst) u32 {
    var t = instSharedResultTemp(inst);
    if (t == @intCast(u32, 0xFFFFFFFF)) {
        switch (inst) {
            .int_cast_checked => |ic| { t = ic.result; },
            .width_wrap => |ww| { t = ww.result; },
            .add_with_overflow => |o| { t = o.result; },
            .sub_with_overflow => |o| { t = o.result; },
            .mul_with_overflow => |o| { t = o.result; },
            .shl_with_overflow => |o| { t = o.result; },
            .neg_with_overflow => |o| { t = o.result; },
            .overflow_flag => |o| { t = o.result; },
            .store_bitfield => |sb| { return @intCast(u32, 0xFFFFFFFF); },
            else => { return @intCast(u32, 0xFFFFFFFF); },
        }
    }
    if (t >= max_temp) { return @intCast(u32, 0xFFFFFFFF); }
    var p = tid_to_pos[@intCast(usize, t)];
    return p;
}

fn dceReleaseOperands(max_temp: u32, tid_to_pos: [*]u32, read_count: [*]u32, inst: lir_mod.LirInst) void {
    switch (inst) {
        .binary => |b| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, b.lhs); dceReleaseReadPos(max_temp, tid_to_pos, read_count, b.rhs); },
        .unary => |u| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, u.operand); },
        .add_with_overflow => |o| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.lhs); dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.rhs); },
        .sub_with_overflow => |o| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.lhs); dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.rhs); },
        .mul_with_overflow => |o| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.lhs); dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.rhs); },
        .shl_with_overflow => |o| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.lhs); dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.rhs); },
        .neg_with_overflow => |o| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.value); },
        .overflow_flag => |o| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.lhs); dceReleaseReadPos(max_temp, tid_to_pos, read_count, o.rhs); },
        .int_cast => |ic| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, ic.value); },
        .int_cast_checked => |ic| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, ic.value); },
        .width_wrap => |ww| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, ww.value); },
        .float_cast => |fc| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, fc.value); },
        .ptr_cast => |pc| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, pc.value); },
        .int_to_float => |itf| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, itf.value); },
        .int_to_ptr => |itp| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, itp.value); },
        .ptr_to_int => |pti| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, pti.value); },
        .make_slice => |ms| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, ms.ptr); dceReleaseReadPos(max_temp, tid_to_pos, read_count, ms.len); },
        .addr_of => |a| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, a.operand); },
        .addr_of_field => |a| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, a.base); },
        .wrap_optional => |w| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, w.value); },
        .wrap_error_ok => |w| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, w.value); },
        .wrap_error_err => |w| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, w.value); },
        .unwrap_optional => |u| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, u.value); },
        .unwrap_optional_checked => |u| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, u.value); },
        .unwrap_optional_abi => |u| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, u.value); },
        .check_optional => |c| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, c.value); },
        .check_trap => |ct| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, ct.cond); },
        .unwrap_error_payload => |u| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, u.value); },
        .unwrap_error_code => |u| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, u.value); },
        .check_error => |c| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, c.value); },
        .load => |l| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, l.ptr); },
        .load_field => |lf| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, lf.base); },
        .load_bitfield => |lb| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, lb.base); },
        .store_bitfield => |sb| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, sb.base); dceReleaseReadPos(max_temp, tid_to_pos, read_count, sb.value); },
        .load_index => |li| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, li.base); dceReleaseReadPos(max_temp, tid_to_pos, read_count, li.index); },
        .assign => |a| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, a.src); },
        .assign_field => |a| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, a.base); dceReleaseReadPos(max_temp, tid_to_pos, read_count, a.src); },
        .assign_index => |a| { dceReleaseReadPos(max_temp, tid_to_pos, read_count, a.base); dceReleaseReadPos(max_temp, tid_to_pos, read_count, a.index); dceReleaseReadPos(max_temp, tid_to_pos, read_count, a.src); },
        else => {},
    }
}

 pub fn emitFunctionBody(emitter: *C89Emitter, lir_fn: *LirFunction) void {
    bufferedWriterFlush(&emitter.writer);
    var bfn_m: []const u8 = "BFN:p"; pal.markerWriteInt(bfn_m, @intCast(u32, emitter.writer.pos));
    emitter.current_fn = lir_fn;
    emitter.current_fn_scope = nm_mod.nameManglerFnScope(emitter.mangler, lir_fn.name_id, lir_fn.module_id);
    emitter.dedup_count = @intCast(u32, 0);
    emitter.temp_global_map.count = @intCast(usize, 0);
    var tg_cap: usize = @intCast(usize, 0);
    while (tg_cap < emitter.temp_global_map.capacity) : (tg_cap += @intCast(usize, 1)) {
        emitter.temp_global_map.occupied[tg_cap] = @intCast(u8, 0);
    }
    var tg_pre_bb: usize = @intCast(usize, 0);
    while (tg_pre_bb < lir_fn.blocks.len) : (tg_pre_bb += @intCast(usize, 1)) {
        var tg_pre_b = &lir_fn.blocks.items[tg_pre_bb];
        var tg_pre_ii: usize = @intCast(usize, 0);
        while (tg_pre_ii < tg_pre_b.insts.len) : (tg_pre_ii += @intCast(usize, 1)) {
            var tg_pre_inst = tg_pre_b.insts.items[tg_pre_ii];
            switch (tg_pre_inst) {
                .load_global => |lg_pre| {
                    var lg_pre_tid = hoistedTypeId(emitter, lg_pre.result);
                    var lg_pre_mid = nm_mod.nameManglerMangleGlobal(emitter.mangler, emitter.registry, lg_pre.name_id, lg_pre.module_id, lg_pre_tid);
                    hash_mod.u32ToU32MapPut(&emitter.temp_global_map, lg_pre.result, lg_pre_mid);
                },
                else => {},
            }
        }
    }
    var bb_used_cap: u32 = @intCast(u32, 1);
    var bbcap_idx: usize = @intCast(usize, 0);
    while (bbcap_idx < lir_fn.blocks.len) : (bbcap_idx += @intCast(usize, 1)) {
        var bbcap = &lir_fn.blocks.items[bbcap_idx];
        if (bbcap.id >= bb_used_cap) { bb_used_cap = bbcap.id + @intCast(u32, 1); }
    }
    var raw_bu = alloc_mod.sandAlloc(emitter.alloc, @intCast(usize, bb_used_cap) * @intCast(usize, 1), @intCast(usize, 1)) catch unreachable;
    var bb_used_arr = @ptrCast([*]u8, raw_bu);
    var bu_z: u32 = @intCast(u32, 0);
    while (bu_z < bb_used_cap) : (bu_z += @intCast(u32, 1)) { bb_used_arr[@intCast(usize, bu_z)] = @intCast(u8, 0); }
    var bu_idx: usize = @intCast(usize, 0);
    while (bu_idx < lir_fn.blocks.len) : (bu_idx += @intCast(usize, 1)) {
        var bub = &lir_fn.blocks.items[bu_idx];
        var bu_ii: usize = @intCast(usize, 0);
        while (bu_ii < bub.insts.len) : (bu_ii += @intCast(usize, 1)) {
            var buinst = bub.insts.items[bu_ii];
            switch (buinst) {
                .jump => |jb| { if (jb < bb_used_cap) { bb_used_arr[@intCast(usize, jb)] = @intCast(u8, 1); } },
                .branch => |br| { if (br.then_bb < bb_used_cap) { bb_used_arr[@intCast(usize, br.then_bb)] = @intCast(u8, 1); } if (br.else_bb < bb_used_cap) { bb_used_arr[@intCast(usize, br.else_bb)] = @intCast(u8, 1); } },
                .switch_br => |sw| {
                    var swi: u32 = sw.cases_start;
                    var swend = sw.cases_start + sw.cases_count;
                    while (swi < swend) : (swi += @intCast(u32, 1)) {
                        var swc = emitter.switch_cases.items[@intCast(usize, swi)];
                        if (swc.target_bb < bb_used_cap) { bb_used_arr[@intCast(usize, swc.target_bb)] = @intCast(u8, 1); }
                    }
                    if (sw.else_bb < bb_used_cap) { bb_used_arr[@intCast(usize, sw.else_bb)] = @intCast(u8, 1); }
                },
                .load_bitfield => {},
                .store_bitfield => {},
                else => {},
            }
        }
    }
    emitter.bb_used = bb_used_arr;
    emitter.bb_used_count = bb_used_cap;
    var upi: u32 = @intCast(u32, 0);
    while (upi < @intCast(u32, lir_fn.params.len)) : (upi += @intCast(u32, 1)) {
        if (isLocalPosUsed(emitter, upi) == @intCast(u8, 0)) {
            var up_name = nm_mod.nameManglerMintLocal(emitter.mangler, lir_fn.params.items[@intCast(usize, upi)].name_id, emitter.current_fn_scope);
            bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
            var up0: []const u8 = "(void)";
            bufferedWriterWrite(&emitter.writer, up0);
            bufferedWriterWrite(&emitter.writer, up_name);
            var up1: []const u8 = ";\n";
            bufferedWriterWrite(&emitter.writer, up1);
        }
    }
    var bb_idx: usize = @intCast(usize, 0);
    while (bb_idx < lir_fn.blocks.len) : (bb_idx += @intCast(usize, 1)) {
        var bb = &lir_fn.blocks.items[bb_idx];
        if (bb.id > @intCast(u32, 0)) {
            if (bb.id < bb_used_cap and bb_used_arr[@intCast(usize, bb.id)] != @intCast(u8, 0)) {
                bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
                var l1: []const u8 = "z_bb_";
                bufferedWriterWrite(&emitter.writer, l1);
                var nb: [16]u8 = undefined;
                var nl = itoa_mod.itoa(bb.id, nb[0..]);
                var ns = @intCast(u32, @intCast(u32, 15) - nl);
                var si: usize = @intCast(usize, ns);
                var ei: usize = @intCast(usize, 15);
                bufferedWriterWrite(&emitter.writer, nb[si..ei]);
                // C89 requires a statement after a label; a basic block that
                // ends the function/compound statement would otherwise trip
                // -Wpedantic ("label at end of compound statement").
                var l2: []const u8 = ": ;\n";
                bufferedWriterWrite(&emitter.writer, l2);
            }
        }
        var inst_idx: usize = @intCast(usize, 0);
        while (inst_idx < bb.insts.len) : (inst_idx += @intCast(usize, 1)) {
            var inst = bb.insts.items[inst_idx];
            var dce_rp = dceResultPos(emitter.d4_max_temp, emitter.d4_t2p, inst);
            if (dce_rp != @intCast(u32, 0xFFFFFFFF)) {
                if (emitter.d4_dead[@intCast(usize, dce_rp)] == @intCast(u8, 1)) { continue; }
                if (emitter.nest_ok != @intCast(u8, 0)) {
                    var nt = lir_fn.hoisted_temps.items[@intCast(usize, dce_rp)].temp_id;
                    if (nt < emitter.nest_max and emitter.nest_inl[@intCast(usize, nt)] == @intCast(u8, 1)) { continue; }
                }
            }
            var dbg_line_before = emitter.writer.line;
            emitInst(emitter, inst, bb_idx, inst_idx);
            debugMapEmitInst(emitter, bb_idx, inst_idx, dbg_line_before);
        }
    }
    emitter.indent -= @intCast(u32, 1);
    var cl: []const u8 = "}\n\n";
    bufferedWriterWrite(&emitter.writer, cl);
    var bfx_m: []const u8 = "BFX:p"; pal.markerWriteInt(bfx_m, @intCast(u32, emitter.writer.pos));
}


// Companion build-script emission (Task 5). The compiler knows the exact
// emitted `.c` set and the target, so it enumerates the sources (compiler
// module stems first, runtime sources last), passes the include path (`.`),
// links the runtime set, and adds the winsock link library iff a
// `net_prelude.h` c-include was emitted. build_target.sh is emitted always;
// the MSVC `cl` and OpenWatcom scripts only for the windows target (-osw).
fn moduleHasInclude(emitter: *C89Emitter, module_id: u32, target: []const u8) u8 {
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    var m = mods[@intCast(usize, module_id)];
    var i: usize = @intCast(usize, 0);
    while (i < m.c_includes.len) : (i += @intCast(usize, 1)) {
        var inc_str = interner_mod.stringInternerGet(emitter.interner, m.c_includes.items[i]);
        if (inc_str.len != target.len) continue;
        var eq: u8 = @intCast(u8, 1);
        var j: usize = @intCast(usize, 0);
        while (j < inc_str.len) : (j += @intCast(usize, 1)) {
            if (inc_str[j] != target[j]) { eq = @intCast(u8, 0); break; }
        }
        if (eq != @intCast(u8, 0)) return @intCast(u8, 1);
    }
    return @intCast(u8, 0);
}

fn scriptIncludeEmitted(emitter: *C89Emitter, target: []const u8) u8 {
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    var i: usize = @intCast(usize, 0);
    while (i < mods.len) : (i += @intCast(usize, 1)) {
        var m = mods[i];
        if (hash_mod.u32ToU32MapGet(&emitter.reachable, m.id) == null) continue;
        if (moduleHasInclude(emitter, m.id, target) != @intCast(u8, 0)) return @intCast(u8, 1);
    }
    return @intCast(u8, 0);
}

fn scriptNetEmitted(emitter: *C89Emitter) u8 {
    var target: []const u8 = "<net_prelude.h>";
    return scriptIncludeEmitted(emitter, target);
}

// std_gfx_pal is the only emitted module that @cIncludes <ddraw.h>. A program
// that reaches it needs the GUI link libraries (user32/gdi32); DDraw itself is
// loaded dynamically at runtime, so no ddraw import library is added.
fn scriptGfxEmitted(emitter: *C89Emitter) u8 {
    var target: []const u8 = "<ddraw.h>";
    return scriptIncludeEmitted(emitter, target);
}

fn scriptStdOsEmitted(emitter: *C89Emitter) u8 {
    var target: []const u8 = "<std_os_prelude.h>";
    return scriptIncludeEmitted(emitter, target);
}

fn scriptStdTimeEmitted(emitter: *C89Emitter) u8 {
    var target: []const u8 = "<std_time_prelude.h>";
    return scriptIncludeEmitted(emitter, target);
}

fn scriptStdPageEmitted(emitter: *C89Emitter) u8 {
    var target: []const u8 = "<std_page_prelude.h>";
    return scriptIncludeEmitted(emitter, target);
}

fn writeModuleStem(writer: *BufferedWriter, emitter: *C89Emitter, module_id: u32) void {
    bufferedWriterWrite(writer, moduleQualifiedName(emitter, module_id));
}

// D3-10: emit one `<prefix><module-stem><suffix>` entry per reachable module,
// in registry order. Shared by the five compiler build-script loops.
fn writeReachableModuleList(writer: *BufferedWriter, emitter: *C89Emitter, prefix: []const u8, suffix: []const u8) void {
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    var i: usize = @intCast(usize, 0);
    while (i < mods.len) : (i += @intCast(usize, 1)) {
        var m = mods[i];
        if (hash_mod.u32ToU32MapGet(&emitter.reachable, m.id) == null) continue;
        bufferedWriterWrite(writer, prefix);
        writeModuleStem(writer, emitter, m.id);
        bufferedWriterWrite(writer, suffix);
    }
}

pub fn emitBuildTargetSh(writer: *BufferedWriter, emitter: *C89Emitter, net_emitted: u8, win_profile: WinProfile) void {
    // Split the 1255-byte script template at the source so neither emitted C
    // string constant exceeds C90's 509-character minimum: gcc's
    // -Woverlength-strings counts the post-concatenation length, so emitting
    // adjacent literals is not enough. The two writes concatenate in the
    // emitted script byte-for-byte.
    var h0a: []const u8 = "#!/bin/sh\nchmod +x \"$0\" 2>/dev/null || true\n# build_target.sh - generated by zig1\n# usage: sh build_target.sh [TARGET] [OUT]\n#   TARGET: linux (default) or mingw\n#   OUT:    output binary (default: prog on linux, prog.exe on mingw)\n# REDISTRIBUTION: on mingw this is the Win9x DEFAULT no-CRT build: a single EXE\n#   importing only KERNEL32 (+WINMM/WSOCK32 when used), no msvcrt.dll.\n";
    bufferedWriterWrite(writer, h0a);
    var h0b: []const u8 = "#   A CRT-linked NT build is emitted by the compiler's `-osw nt` profile (this\n#   script then carries -DZIG_WIN_NT and does not use -nostdlib).\n# Status: design-verified; hardware verification pending.\n";
    bufferedWriterWrite(writer, h0b);
    var h0c: []const u8 = "# WARNING POLICY: this script does NOT enable warnings-as-errors (no -Werror here),\n# so compiler warnings are non-fatal and the build still produces the binary.\n# If the build stops with a hard error, the emitted C is invalid for this toolchain:\n# please report it as a bug (include the failing compiler output above).\n# If you add -Werror yourself, drop it to see the warning without failing.\n";
    bufferedWriterWrite(writer, h0c);
    var h0d: []const u8 = "set -e\ncd \"$(dirname \"$0\")\"\nTARGET=${1:-linux}\nOUT=$2\ncase \"$TARGET\" in\n  linux)\n    CC=gcc\n    CFLAGS=\"-m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign -Wno-implicit-function-declaration -I .\"\n    LDFLAGS=\"-m32 -O0\"\n    LIBS=\"\"\n    [ -n \"$OUT\" ] || OUT=prog\n    ;;\n";
    bufferedWriterWrite(writer, h0d);
    var h1: []const u8 = "  mingw)\n    CC=i686-w64-mingw32-gcc\n    CFLAGS=\"";
    bufferedWriterWrite(writer, h1);
    var sh_flags: []const u8 = "-m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign -Wno-implicit-function-declaration -DZIG_NO_CRT -I .";
    var sh_ld: []const u8 = "-m32 -nostdlib -Wl,-e,_mainCRTStartup";
    var sh_libs: []const u8 = "-lgcc -lkernel32 -lwinmm";
    if (win_profile == WinProfile.nt) {
        sh_flags = "-m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign -Wno-implicit-function-declaration -DZIG_WIN_NT -I .";
        sh_ld = "-m32";
        sh_libs = "-lwinmm";
    }
    bufferedWriterWrite(writer, sh_flags);
    var h1b: []const u8 = "\"\n    LDFLAGS=\"";
    bufferedWriterWrite(writer, h1b);
    bufferedWriterWrite(writer, sh_ld);
    var h1c: []const u8 = "\"\n    LIBS=\"";
    bufferedWriterWrite(writer, h1c);
    bufferedWriterWrite(writer, sh_libs);
    if (net_emitted != @intCast(u8, 0)) {
        var nl: []const u8 = " -lwsock32";
        bufferedWriterWrite(writer, nl);
    }
    var h2: []const u8 = "\"\n    [ -n \"$OUT\" ] || OUT=prog.exe\n    ;;\n  *)\n    echo \"Unknown target: $TARGET\"; exit 1\n    ;;\nesac\necho \"Building for $TARGET...\"\n";
    bufferedWriterWrite(writer, h2);
    var sh_cpre: []const u8 = "$CC $CFLAGS -c ";
    var sh_csuf: []const u8 = ".c\n";
    writeReachableModuleList(writer, emitter, sh_cpre, sh_csuf);
    var rt: []const u8 = "$CC $CFLAGS -c zig_runtime.c\n$CC $CFLAGS -c zig_pal.c\n$CC $CFLAGS -c zig_nocrt.c\n$CC $CFLAGS -c c_exit.c\n";
    bufferedWriterWrite(writer, rt);
    // Link order is intentional: compiler module objects first, runtime sources
    // last. This differs from the older seed recipe's alphabetical `*.o` glob; the
    // GNU linker image is link-order-sensitive, so determinism (shared order with
    // the compiler's own enumeration) is preferred over matching the glob order.
    var lc: []const u8 = "# Link order: modules first, runtime sources last (intentional).\n# The GNU linker is link-order-sensitive; this is our deterministic order,\n# not the seed recipe's alphabetical *.o glob.\n";
    bufferedWriterWrite(writer, lc);
    var lp: []const u8 = "$CC $LDFLAGS";
    bufferedWriterWrite(writer, lp);
    var sh_lpre: []const u8 = " ";
    var sh_lsuf: []const u8 = ".o";
    writeReachableModuleList(writer, emitter, sh_lpre, sh_lsuf);
    var tail: []const u8 = " zig_runtime.o zig_pal.o zig_nocrt.o c_exit.o -o \"$OUT\" $LIBS\necho \"Built: $OUT\"\n";
    bufferedWriterWrite(writer, tail);
}
fn writeWin9xNote(writer: *BufferedWriter) void {
    var n: []const u8 = "REM Win9x command.com redirects stdout only: 00.txt holds commands+stdout; OWC writes per-TU *.err; MinGW gcc stderr shows on the console.\n";
    bufferedWriterWrite(writer, n);
}

fn writeBatCompileLogged(writer: *BufferedWriter, prefix: []const u8, name: []const u8, suffix: []const u8) void {
    var e: []const u8 = "echo ";
    bufferedWriterWrite(writer, e);
    bufferedWriterWrite(writer, prefix);
    bufferedWriterWrite(writer, name);
    bufferedWriterWrite(writer, suffix);
    var l: []const u8 = " >> 00.txt\n";
    bufferedWriterWrite(writer, l);
    bufferedWriterWrite(writer, prefix);
    bufferedWriterWrite(writer, name);
    bufferedWriterWrite(writer, suffix);
    var r: []const u8 = " >> 00.txt\nif errorlevel 1 goto z98_fail\n";
    bufferedWriterWrite(writer, r);
}

fn writeBatLoggedCommand(writer: *BufferedWriter, cmd: []const u8) void {
    var e: []const u8 = "echo ";
    bufferedWriterWrite(writer, e);
    bufferedWriterWrite(writer, cmd);
    var l: []const u8 = " >> 00.txt\n";
    bufferedWriterWrite(writer, l);
    bufferedWriterWrite(writer, cmd);
    var r: []const u8 = " >> 00.txt\nif errorlevel 1 goto z98_fail\n";
    bufferedWriterWrite(writer, r);
}

fn writeBatSetupLine(writer: *BufferedWriter, content: []const u8, target: []const u8, append: u8) void {
    var e0: []const u8 = "echo echo ";
    bufferedWriterWrite(writer, e0);
    bufferedWriterWrite(writer, content);
    if (append != @intCast(u8, 0)) {
        var a0: []const u8 = " ^>^> ";
        bufferedWriterWrite(writer, a0);
    } else {
        var a1: []const u8 = " ^> ";
        bufferedWriterWrite(writer, a1);
    }
    bufferedWriterWrite(writer, target);
    var l0: []const u8 = " >> 00.txt\n";
    bufferedWriterWrite(writer, l0);
    var e1: []const u8 = "echo ";
    bufferedWriterWrite(writer, e1);
    bufferedWriterWrite(writer, content);
    if (append != @intCast(u8, 0)) {
        var a2: []const u8 = " >> ";
        bufferedWriterWrite(writer, a2);
    } else {
        var a3: []const u8 = " > ";
        bufferedWriterWrite(writer, a3);
    }
    bufferedWriterWrite(writer, target);
    var l1: []const u8 = "\n";
    bufferedWriterWrite(writer, l1);
}

fn writeBatDelIfExists(writer: *BufferedWriter, target: []const u8) void {
    var e0: []const u8 = "echo if exist ";
    bufferedWriterWrite(writer, e0);
    bufferedWriterWrite(writer, target);
    var d0: []const u8 = " del ";
    bufferedWriterWrite(writer, d0);
    bufferedWriterWrite(writer, target);
    var l0: []const u8 = " >> 00.txt\n";
    bufferedWriterWrite(writer, l0);
    var e1: []const u8 = "if exist ";
    bufferedWriterWrite(writer, e1);
    bufferedWriterWrite(writer, target);
    var d1: []const u8 = " del ";
    bufferedWriterWrite(writer, d1);
    bufferedWriterWrite(writer, target);
    var l1: []const u8 = "\n";
    bufferedWriterWrite(writer, l1);
}

fn writeBatLoggedModuleCompiles(writer: *BufferedWriter, emitter: *C89Emitter, prefix: []const u8) void {
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    var i: usize = @intCast(usize, 0);
    while (i < mods.len) : (i += @intCast(usize, 1)) {
        var m = mods[i];
        if (hash_mod.u32ToU32MapGet(&emitter.reachable, m.id) == null) continue;
        writeBatCompileLogged(writer, prefix, moduleQualifiedName(emitter, m.id), ".c");
    }
}

fn reachableModuleCount(emitter: *C89Emitter) usize {
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    var n: usize = @intCast(usize, 0);
    var i: usize = @intCast(usize, 0);
    while (i < mods.len) : (i += @intCast(usize, 1)) {
        var m = mods[i];
        if (hash_mod.u32ToU32MapGet(&emitter.reachable, m.id) != null) n += 1;
    }
    return n;
}

fn writeMingwObjName(writer: *BufferedWriter, emitter: *C89Emitter, reach_n: usize, k: usize) void {
    if (k < reach_n) {
        var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
        var i: usize = @intCast(usize, 0);
        var seen: usize = @intCast(usize, 0);
        while (i < mods.len) : (i += @intCast(usize, 1)) {
            var m = mods[i];
            if (hash_mod.u32ToU32MapGet(&emitter.reachable, m.id) == null) continue;
            if (seen == k) {
                writeModuleStem(writer, emitter, m.id);
                var o: []const u8 = ".o";
                bufferedWriterWrite(writer, o);
                return;
            }
            seen += 1;
        }
        return;
    }
    var r = k - reach_n;
    if (r == 0) {
        var s0: []const u8 = "zig_runtime.o";
        bufferedWriterWrite(writer, s0);
    } else if (r == 1) {
        var s1: []const u8 = "zig_pal.o";
        bufferedWriterWrite(writer, s1);
    } else if (r == 2) {
        var s2: []const u8 = "zig_nocrt.o";
        bufferedWriterWrite(writer, s2);
    } else {
        var s3: []const u8 = "c_exit.o";
        bufferedWriterWrite(writer, s3);
    }
}

fn writeMingwPartialCmd(writer: *BufferedWriter, emitter: *C89Emitter, reach_n: usize, chunk_idx: usize, start: usize, end: usize) void {
    var p: []const u8 = "gcc -m32 -nostdlib -r -o z98_l";
    bufferedWriterWrite(writer, p);
    var nb: [10]u8 = undefined;
    var nl = itoa_mod.itoa(@intCast(u32, chunk_idx + 1), nb[0..]);
    var ns = @intCast(usize, 9) - @intCast(usize, nl);
    bufferedWriterWrite(writer, nb[ns..@intCast(usize, 9)]);
    var o: []const u8 = ".o";
    bufferedWriterWrite(writer, o);
    var k = start;
    while (k < end) : (k += 1) {
        var sp: []const u8 = " ";
        bufferedWriterWrite(writer, sp);
        writeMingwObjName(writer, emitter, reach_n, k);
    }
}

fn writeMingwPartialLogged(writer: *BufferedWriter, emitter: *C89Emitter, reach_n: usize, chunk_idx: usize, start: usize, end: usize) void {
    var e: []const u8 = "echo ";
    bufferedWriterWrite(writer, e);
    writeMingwPartialCmd(writer, emitter, reach_n, chunk_idx, start, end);
    var l: []const u8 = " >> 00.txt\n";
    bufferedWriterWrite(writer, l);
    writeMingwPartialCmd(writer, emitter, reach_n, chunk_idx, start, end);
    var r: []const u8 = " >> 00.txt\nif errorlevel 1 goto z98_fail\n";
    bufferedWriterWrite(writer, r);
}

fn writeMingwFinalCmd(writer: *BufferedWriter, chunk_count: usize, nocrt: u8, net_emitted: u8, gfx_emitted: u8) void {
    var p: []const u8 = "gcc -m32 -mconsole -static-libgcc -o prog.exe";
    bufferedWriterWrite(writer, p);
    var c: usize = @intCast(usize, 0);
    while (c < chunk_count) : (c += 1) {
        var sp: []const u8 = " z98_l";
        bufferedWriterWrite(writer, sp);
        var nb: [10]u8 = undefined;
        var nl = itoa_mod.itoa(@intCast(u32, c + 1), nb[0..]);
        var ns = @intCast(usize, 9) - @intCast(usize, nl);
        bufferedWriterWrite(writer, nb[ns..@intCast(usize, 9)]);
        var o: []const u8 = ".o";
        bufferedWriterWrite(writer, o);
    }
    if (nocrt != @intCast(u8, 0)) {
        var l0: []const u8 = " -nostdlib -Wl,-e,_mainCRTStartup -lgcc -lkernel32 -lwinmm";
        bufferedWriterWrite(writer, l0);
    } else {
        var l1: []const u8 = " -lkernel32 -lwinmm";
        bufferedWriterWrite(writer, l1);
    }
    if (gfx_emitted != @intCast(u8, 0)) {
        var g: []const u8 = " -luser32 -lgdi32";
        bufferedWriterWrite(writer, g);
    }
    if (net_emitted != @intCast(u8, 0)) {
        var n: []const u8 = " -lwsock32";
        bufferedWriterWrite(writer, n);
    }
}

fn emitMingwChunkedLink(writer: *BufferedWriter, emitter: *C89Emitter, net_emitted: u8, nocrt: u8) void {
    var gfx_emitted = scriptGfxEmitted(emitter);
    var reach_n = reachableModuleCount(emitter);
    var total = reach_n + 4;
    var chunk_count = (total + 17) / 18;
    if (chunk_count == 0) chunk_count = 1;
    var c: usize = @intCast(usize, 0);
    while (c < chunk_count) : (c += 1) {
        var start = c * 18;
        var end = start + 18;
        if (end > total) end = total;
        writeMingwPartialLogged(writer, emitter, reach_n, c, start, end);
    }
    var e: []const u8 = "echo ";
    bufferedWriterWrite(writer, e);
    writeMingwFinalCmd(writer, chunk_count, nocrt, net_emitted, gfx_emitted);
    var l: []const u8 = " >> 00.txt\n";
    bufferedWriterWrite(writer, l);
    writeMingwFinalCmd(writer, chunk_count, nocrt, net_emitted, gfx_emitted);
    var r: []const u8 = " >> 00.txt\nif errorlevel 1 goto z98_fail\necho Built: prog.exe >> 00.txt\ngoto z98_done\n:z98_fail\necho BUILD FAILED >> 00.txt\necho see *.err for OWC or the console for MinGW stderr >> 00.txt\n:z98_done\n";
    bufferedWriterWrite(writer, r);
}

pub fn emitBuildTargetNocrtBat(writer: *BufferedWriter, emitter: *C89Emitter, net_emitted: u8, win_profile: WinProfile) void {
    var gfx_emitted = scriptGfxEmitted(emitter);
    var h0a: []const u8 = "@echo off\nREM build_target_nocrt.bat - generated by zig1 (MSVC cl, Win9x no-CRT DEFAULT)\nREM REDISTRIBUTION: single EXE, no msvcrt.dll. Imports only OS DLLs.\nREM PREREQ: fresh window + VCVARS32.BAT first (sets INCLUDE/LIB); not with the Watcom env.\n";
    bufferedWriterWrite(writer, h0a);
    writeWin9xNote(writer);
    var h0b: []const u8 = "REM Run from the emitted output directory. Output: prog.exe\necho === build_target_nocrt.bat === > 00.txt\n";
    bufferedWriterWrite(writer, h0b);
    var h0c: []const u8 = "REM Edit CL_EXE/LINK_EXE below to absolute paths if another toolchain\nREM shadows cl.exe/link.exe (space-free; use the 8.3 PROGRA~1 form).\necho set CL_EXE=cl >> 00.txt\nset CL_EXE=cl\nif errorlevel 1 goto z98_fail\necho set LINK_EXE=link >> 00.txt\nset LINK_EXE=link\nif errorlevel 1 goto z98_fail\necho Compiling... >> 00.txt\n";
    bufferedWriterWrite(writer, h0c);
    var cc1: []const u8 = "/c /Op /nologo /O2 /W3 /Zl";
    writeBatSetupLine(writer, cc1, "z98_cc.rsp", @intCast(u8, 0));
    var cc2: []const u8 = "/D_WIN32 /DZIG_WIN32 /DZIG_NO_CRT /DWINVER=0x0410 /D_WIN32_WINNT=0x0410 /D_CRT_SECURE_NO_WARNINGS /D_CRT_NONSTDC_NO_DEPRECATE /I.";
    if (win_profile == WinProfile.nt) {
        cc2 = "/D_WIN32 /DZIG_WIN32 /DZIG_WIN_NT /DZIG_NO_CRT /DWINVER=0x0410 /D_WIN32_WINNT=0x0410 /D_CRT_SECURE_NO_WARNINGS /D_CRT_NONSTDC_NO_DEPRECATE /I.";
    }
    writeBatSetupLine(writer, cc2, "z98_cc.rsp", @intCast(u8, 1));
    var bat_prefix: []const u8 = "%CL_EXE% @z98_cc.rsp ";
    writeBatLoggedModuleCompiles(writer, emitter, bat_prefix);
    writeBatCompileLogged(writer, bat_prefix, "zig_runtime", ".c");
    writeBatCompileLogged(writer, bat_prefix, "zig_pal", ".c");
    writeBatCompileLogged(writer, bat_prefix, "zig_nocrt", ".c");
    writeBatCompileLogged(writer, bat_prefix, "c_exit", ".c");
    var lk: []const u8 = "echo Linking... >> 00.txt\n";
    bufferedWriterWrite(writer, lk);
    writeBatDelIfExists(writer, "z98_link.rsp");
    writeBatSetupLine(writer, "/NODEFAULTLIB", "z98_link.rsp", @intCast(u8, 1));
    writeBatSetupLine(writer, "/subsystem:console,4.0", "z98_link.rsp", @intCast(u8, 1));
    writeBatSetupLine(writer, "/STACK:2097152", "z98_link.rsp", @intCast(u8, 1));
    writeBatSetupLine(writer, "/entry:_mainCRTStartup@0", "z98_link.rsp", @intCast(u8, 1));
    var mods = mr_mod.moduleRegistryGetModules(emitter.module_reg);
    var i: usize = @intCast(usize, 0);
    while (i < mods.len) : (i += @intCast(usize, 1)) {
        var m = mods[i];
        if (hash_mod.u32ToU32MapGet(&emitter.reachable, m.id) == null) continue;
        bufferedWriterWrite(writer, "echo echo ");
        writeModuleStem(writer, emitter, m.id);
        bufferedWriterWrite(writer, ".obj ^>^> z98_link.rsp >> 00.txt\necho ");
        writeModuleStem(writer, emitter, m.id);
        bufferedWriterWrite(writer, ".obj >> z98_link.rsp\n");
    }
    writeBatSetupLine(writer, "zig_runtime.obj", "z98_link.rsp", @intCast(u8, 1));
    writeBatSetupLine(writer, "zig_pal.obj", "z98_link.rsp", @intCast(u8, 1));
    writeBatSetupLine(writer, "zig_nocrt.obj", "z98_link.rsp", @intCast(u8, 1));
    writeBatSetupLine(writer, "c_exit.obj", "z98_link.rsp", @intCast(u8, 1));
    var link_libs: []const u8 = "kernel32.lib winmm.lib libcmt.lib";
    if (net_emitted != @intCast(u8, 0) and gfx_emitted != @intCast(u8, 0)) {
        link_libs = "kernel32.lib winmm.lib wsock32.lib user32.lib gdi32.lib libcmt.lib";
    } else if (net_emitted != @intCast(u8, 0)) {
        link_libs = "kernel32.lib winmm.lib wsock32.lib libcmt.lib";
    } else if (gfx_emitted != @intCast(u8, 0)) {
        link_libs = "kernel32.lib winmm.lib user32.lib gdi32.lib libcmt.lib";
    }
    writeBatSetupLine(writer, link_libs, "z98_link.rsp", @intCast(u8, 1));
    writeBatSetupLine(writer, "/out:prog.exe", "z98_link.rsp", @intCast(u8, 1));
    writeBatLoggedCommand(writer, "%LINK_EXE% @z98_link.rsp");
    var tail: []const u8 = "echo Built: prog.exe >> 00.txt\ngoto z98_done\n:z98_fail\necho BUILD FAILED >> 00.txt\necho see *.err for OWC or the console for MinGW stderr >> 00.txt\n:z98_done\n";
    bufferedWriterWrite(writer, tail);
}

pub fn emitBuildTargetCrtBat(writer: *BufferedWriter, emitter: *C89Emitter, net_emitted: u8, win_profile: WinProfile) void {
    var gfx_emitted = scriptGfxEmitted(emitter);
    var h0a: []const u8 = "@echo off\nREM build_target_crt.bat - generated by zig1 (MSVC cl, static-CRT ALTERNATE)\nREM REDISTRIBUTION: single EXE, no DLL dependency (static /MT CRT).\nREM Imports only KERNEL32 (+WINMM/WSOCK32 when used); no msvcrt.dll.\nREM PREREQ: fresh window + VCVARS32.BAT first (sets INCLUDE/LIB); not with the Watcom env.\n";
    bufferedWriterWrite(writer, h0a);
    writeWin9xNote(writer);
    var h0b: []const u8 = "REM Run from the emitted output directory. Output: prog.exe\necho === build_target_crt.bat === > 00.txt\n";
    bufferedWriterWrite(writer, h0b);
    var h0c: []const u8 = "REM Edit CL_EXE/LINK_EXE below to absolute paths if another toolchain\nREM shadows cl.exe/link.exe (space-free; use the 8.3 PROGRA~1 form).\necho set CL_EXE=cl >> 00.txt\nset CL_EXE=cl\nif errorlevel 1 goto z98_fail\necho set LINK_EXE=link >> 00.txt\nset LINK_EXE=link\nif errorlevel 1 goto z98_fail\necho Compiling... >> 00.txt\n";
    bufferedWriterWrite(writer, h0c);
    var cc1: []const u8 = "/c /Op /nologo /O2 /W3 /MT";
    writeBatSetupLine(writer, cc1, "z98_cc.rsp", @intCast(u8, 0));
    var cc2: []const u8 = "/D_WIN32 /DZIG_WIN32 /DWINVER=0x0410 /D_WIN32_WINNT=0x0410 /D_CRT_SECURE_NO_WARNINGS /D_CRT_NONSTDC_NO_DEPRECATE /I.";
    if (win_profile == WinProfile.nt) {
        cc2 = "/D_WIN32 /DZIG_WIN32 /DZIG_WIN_NT /DWINVER=0x0410 /D_WIN32_WINNT=0x0410 /D_CRT_SECURE_NO_WARNINGS /D_CRT_NONSTDC_NO_DEPRECATE /I.";
    }
    writeBatSetupLine(writer, cc2, "z98_cc.rsp", @intCast(u8, 1));
    var bat_prefix: []const u8 = "%CL_EXE% @z98_cc.rsp ";
    writeBatLoggedModuleCompiles(writer, emitter, bat_prefix);
    writeBatCompileLogged(writer, bat_prefix, "zig_runtime", ".c");
    writeBatCompileLogged(writer, bat_prefix, "zig_pal", ".c");
    writeBatCompileLogged(writer, bat_prefix, "zig_nocrt", ".c");
    writeBatCompileLogged(writer, bat_prefix, "c_exit", ".c");
    var lk: []const u8 = "echo Linking... >> 00.txt\n";
    bufferedWriterWrite(writer, lk);
    writeBatDelIfExists(writer, "z98_link.rsp");
    writeBatSetupLine(writer, "/nologo /subsystem:console,4.0 /STACK:2097152 /out:prog.exe", "z98_link.rsp", @intCast(u8, 0));
    var link_libs: []const u8 = "*.obj kernel32.lib winmm.lib";
    if (net_emitted != @intCast(u8, 0) and gfx_emitted != @intCast(u8, 0)) {
        link_libs = "*.obj kernel32.lib winmm.lib wsock32.lib user32.lib gdi32.lib";
    } else if (net_emitted != @intCast(u8, 0)) {
        link_libs = "*.obj kernel32.lib winmm.lib wsock32.lib";
    } else if (gfx_emitted != @intCast(u8, 0)) {
        link_libs = "*.obj kernel32.lib winmm.lib user32.lib gdi32.lib";
    }
    writeBatSetupLine(writer, link_libs, "z98_link.rsp", @intCast(u8, 1));
    writeBatLoggedCommand(writer, "%LINK_EXE% @z98_link.rsp");
    var tail: []const u8 = "echo Built: prog.exe >> 00.txt\ngoto z98_done\n:z98_fail\necho BUILD FAILED >> 00.txt\necho see *.err for OWC or the console for MinGW stderr >> 00.txt\n:z98_done\n";
    bufferedWriterWrite(writer, tail);
}

pub fn emitBuildOwcNocrtBat(writer: *BufferedWriter, emitter: *C89Emitter, net_emitted: u8, win_profile: WinProfile) void {
    var h0a: []const u8 = "@echo off\nREM build_owc_nocrt.bat - generated by zig1 (OpenWatcom, Win9x no-CRT DEFAULT)\nREM REDISTRIBUTION: single EXE, no runtime DLL dependency. Imports only OS DLLs.\nREM PREREQ: run C:\\WATCOM\\OWSETENV.BAT in this window first (sets INCLUDE/LIB).\n";
    bufferedWriterWrite(writer, h0a);
    writeWin9xNote(writer);
    var h0b: []const u8 = "REM Run from the emitted output directory. Output: prog.exe\nREM Do not rely on command.com setting a process exit code; this script\nREM appends BUILD FAILED to 00.txt and never Built: on failure.\necho === build_owc_nocrt.bat === > 00.txt\necho Compiling... >> 00.txt\n";
    bufferedWriterWrite(writer, h0b);
    var cc_line: []const u8 = "/fpc /bt=nt /d_WIN32 /dWINVER=0x0410 /dZIG_WIN32 /dZIG_NO_CRT /d_CRT_SECURE_NO_WARNINGS /d_CRT_NONSTDC_NO_DEPRECATE /ox /w4 /zl /sg /i=.";
    if (win_profile == WinProfile.nt) {
        cc_line = "/fpc /bt=nt /d_WIN32 /dWINVER=0x0410 /dZIG_WIN32 /dZIG_WIN_NT /dZIG_NO_CRT /d_CRT_SECURE_NO_WARNINGS /d_CRT_NONSTDC_NO_DEPRECATE /ox /w4 /zl /sg /i=.";
    }
    writeBatSetupLine(writer, cc_line, "z98_cc.rsp", @intCast(u8, 0));
    var owc_prefix: []const u8 = "wcc386 @z98_cc.rsp ";
    writeBatLoggedModuleCompiles(writer, emitter, owc_prefix);
    writeBatCompileLogged(writer, owc_prefix, "zig_runtime", ".c");
    writeBatCompileLogged(writer, owc_prefix, "zig_pal", ".c");
    writeBatCompileLogged(writer, owc_prefix, "zig_nocrt", ".c");
    writeBatCompileLogged(writer, owc_prefix, "c_exit", ".c");
    var lk: []const u8 = "echo Linking... >> 00.txt\n";
    bufferedWriterWrite(writer, lk);
    writeBatDelIfExists(writer, "z98_link.lnk");
    writeBatSetupLine(writer, "system nt", "z98_link.lnk", @intCast(u8, 1));
    writeBatSetupLine(writer, "option nodefaultlibs", "z98_link.lnk", @intCast(u8, 1));
    writeBatSetupLine(writer, "option start=_mainCRTStartup", "z98_link.lnk", @intCast(u8, 1));
    writeBatSetupLine(writer, "option stack=2097152", "z98_link.lnk", @intCast(u8, 1));
    writeBatSetupLine(writer, "file *.obj", "z98_link.lnk", @intCast(u8, 1));
    writeBatSetupLine(writer, "name prog.exe", "z98_link.lnk", @intCast(u8, 1));
    if (net_emitted != @intCast(u8, 0)) {
        writeBatSetupLine(writer, "library kernel32,clib3r,winmm,wsock32", "z98_link.lnk", @intCast(u8, 1));
    } else {
        writeBatSetupLine(writer, "library kernel32,clib3r,winmm", "z98_link.lnk", @intCast(u8, 1));
    }
    writeBatLoggedCommand(writer, "wlink @z98_link.lnk");
    var tail: []const u8 = "echo Built: prog.exe >> 00.txt\ngoto z98_done\n:z98_fail\necho BUILD FAILED >> 00.txt\necho see *.err for OWC or the console for MinGW stderr >> 00.txt\n:z98_done\n";
    bufferedWriterWrite(writer, tail);
}

pub fn emitBuildOwcCrtBat(writer: *BufferedWriter, emitter: *C89Emitter, net_emitted: u8, win_profile: WinProfile) void {
    var h0a: []const u8 = "@echo off\nREM build_owc_crt.bat - generated by zig1 (OpenWatcom, static-runtime ALTERNATE)\nREM REDISTRIBUTION: single EXE, no runtime DLL dependency (static clib).\nREM Imports only KERNEL32 (+WINMM/WSOCK32 when used).\nREM PREREQ: run C:\\WATCOM\\OWSETENV.BAT in this window first (sets INCLUDE/LIB).\n";
    bufferedWriterWrite(writer, h0a);
    writeWin9xNote(writer);
    var h0b: []const u8 = "REM Run from the emitted output directory. Output: prog.exe\nREM Do not rely on command.com setting a process exit code; this script\nREM appends BUILD FAILED to 00.txt and never Built: on failure.\necho === build_owc_crt.bat === > 00.txt\necho Compiling... >> 00.txt\n";
    bufferedWriterWrite(writer, h0b);
    var cc_line: []const u8 = "/fpc /bt=nt /d_WIN32 /dWINVER=0x0410 /dZIG_WIN32 /d_CRT_SECURE_NO_WARNINGS /d_CRT_NONSTDC_NO_DEPRECATE /ox /w4 /sg /i=.";
    if (win_profile == WinProfile.nt) {
        cc_line = "/fpc /bt=nt /d_WIN32 /dWINVER=0x0410 /dZIG_WIN32 /dZIG_WIN_NT /d_CRT_SECURE_NO_WARNINGS /d_CRT_NONSTDC_NO_DEPRECATE /ox /w4 /sg /i=.";
    }
    writeBatSetupLine(writer, cc_line, "z98_cc.rsp", @intCast(u8, 0));
    var owc_prefix: []const u8 = "wcc386 @z98_cc.rsp ";
    writeBatLoggedModuleCompiles(writer, emitter, owc_prefix);
    writeBatCompileLogged(writer, owc_prefix, "zig_runtime", ".c");
    writeBatCompileLogged(writer, owc_prefix, "zig_pal", ".c");
    writeBatCompileLogged(writer, owc_prefix, "zig_nocrt", ".c");
    writeBatCompileLogged(writer, owc_prefix, "c_exit", ".c");
    var lk: []const u8 = "echo Linking... >> 00.txt\n";
    bufferedWriterWrite(writer, lk);
    writeBatDelIfExists(writer, "z98_link.lnk");
    writeBatSetupLine(writer, "system nt", "z98_link.lnk", @intCast(u8, 1));
    writeBatSetupLine(writer, "option stack=2097152", "z98_link.lnk", @intCast(u8, 1));
    writeBatSetupLine(writer, "file *.obj", "z98_link.lnk", @intCast(u8, 1));
    writeBatSetupLine(writer, "name prog.exe", "z98_link.lnk", @intCast(u8, 1));
    if (net_emitted != @intCast(u8, 0)) {
        writeBatSetupLine(writer, "library kernel32,winmm,wsock32", "z98_link.lnk", @intCast(u8, 1));
    } else {
        writeBatSetupLine(writer, "library kernel32,winmm", "z98_link.lnk", @intCast(u8, 1));
    }
    writeBatLoggedCommand(writer, "wlink @z98_link.lnk");
    var tail: []const u8 = "echo Built: prog.exe >> 00.txt\ngoto z98_done\n:z98_fail\necho BUILD FAILED >> 00.txt\necho see *.err for OWC or the console for MinGW stderr >> 00.txt\n:z98_done\n";
    bufferedWriterWrite(writer, tail);
}
// MinGW fallback scripts (Windows-hosted gcc). They are emitted with every
// -osw dump and shipped in the Win9x seed's win/ so a gcc fallback always
// exists when MSVC 6 / OpenWatcom are unavailable. gcc 3.4.5 has no response
// file support, so the scripts keep every command short with explicit
// 18-object partial `gcc -r` links and a short final link.
pub fn emitBuildMingwCrtBat(writer: *BufferedWriter, emitter: *C89Emitter, net_emitted: u8, win_profile: WinProfile) void {
    var h0a: []const u8 = "echo off\nREM build_mingw_crt.bat - generated by zig1 (MinGW gcc, CRT-linked)\nREM REDISTRIBUTION: CRT-linked fallback build; use build_mingw_nocrt.bat for\nREM the single-EXE no-CRT shape.\nREM PREREQ: MinGW bin on PATH. CRT variant: no -DZIG_NO_CRT here.\n";
    bufferedWriterWrite(writer, h0a);
    writeWin9xNote(writer);
    var h0b: []const u8 = "REM Run from the emitted output directory. Output: prog.exe\nREM response-file-free: gcc 3.4.5 has no response-file support; commands are explicit.\necho === build_mingw_crt.bat === > 00.txt\necho Compiling... >> 00.txt\n";
    bufferedWriterWrite(writer, h0b);
    var c_prefix: []const u8 = "gcc -m32 -mconsole -static-libgcc -std=c89 -O2 -pedantic -Wall -c -D_WIN32 -DZIG_WIN32 -DWINVER=0x0410 -D_WIN32_WINNT=0x0410 -D_CRT_SECURE_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -I. ";
    if (win_profile == WinProfile.nt) {
        c_prefix = "gcc -m32 -mconsole -static-libgcc -std=c89 -O2 -pedantic -Wall -c -D_WIN32 -DZIG_WIN32 -DZIG_WIN_NT -DWINVER=0x0410 -D_WIN32_WINNT=0x0410 -D_CRT_SECURE_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -I. ";
    }
    writeBatLoggedModuleCompiles(writer, emitter, c_prefix);
    writeBatCompileLogged(writer, c_prefix, "zig_runtime", ".c");
    writeBatCompileLogged(writer, c_prefix, "zig_pal", ".c");
    writeBatCompileLogged(writer, c_prefix, "zig_nocrt", ".c");
    writeBatCompileLogged(writer, c_prefix, "c_exit", ".c");
    var lk: []const u8 = "echo Linking... >> 00.txt\n";
    bufferedWriterWrite(writer, lk);
    emitMingwChunkedLink(writer, emitter, net_emitted, @intCast(u8, 0));
}

pub fn emitBuildMingwNocrtBat(writer: *BufferedWriter, emitter: *C89Emitter, net_emitted: u8, win_profile: WinProfile) void {
    var h0a: []const u8 = "echo off\nREM build_mingw_nocrt.bat - generated by zig1 (MinGW gcc, Win9x no-CRT)\nREM REDISTRIBUTION: -nostdlib single EXE; entry is the emitted\nREM mainCRTStartup. Mirrors scripts/win32_cross/cross_nocrt.sh.\nREM PREREQ: MinGW bin on PATH. No-CRT variant: -DZIG_NO_CRT + -nostdlib link.\n";
    bufferedWriterWrite(writer, h0a);
    writeWin9xNote(writer);
    var h0b: []const u8 = "REM Run from the emitted output directory. Output: prog.exe\nREM response-file-free: gcc 3.4.5 has no response-file support; commands are explicit.\necho === build_mingw_nocrt.bat === > 00.txt\necho Compiling... >> 00.txt\n";
    bufferedWriterWrite(writer, h0b);
    var c_prefix: []const u8 = "gcc -m32 -mconsole -static-libgcc -std=c89 -O2 -pedantic -Wall -c -D_WIN32 -DZIG_WIN32 -DZIG_NO_CRT -DWINVER=0x0410 -D_WIN32_WINNT=0x0410 -D_CRT_SECURE_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -I. ";
    if (win_profile == WinProfile.nt) {
        c_prefix = "gcc -m32 -mconsole -static-libgcc -std=c89 -O2 -pedantic -Wall -c -D_WIN32 -DZIG_WIN32 -DZIG_WIN_NT -DZIG_NO_CRT -DWINVER=0x0410 -D_WIN32_WINNT=0x0410 -D_CRT_SECURE_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -I. ";
    }
    writeBatLoggedModuleCompiles(writer, emitter, c_prefix);
    writeBatCompileLogged(writer, c_prefix, "zig_runtime", ".c");
    writeBatCompileLogged(writer, c_prefix, "zig_pal", ".c");
    writeBatCompileLogged(writer, c_prefix, "zig_nocrt", ".c");
    writeBatCompileLogged(writer, c_prefix, "c_exit", ".c");
    var lk: []const u8 = "echo Linking... >> 00.txt\n";
    bufferedWriterWrite(writer, lk);
    emitMingwChunkedLink(writer, emitter, net_emitted, @intCast(u8, 1));
}

pub fn emitBuildTargetAliasBat(writer: *BufferedWriter, crt: bool) void {
    var h0: []const u8 = "@echo off\nREM Compatibility alias; ";
    bufferedWriterWrite(writer, h0);
    if (crt) {
        var t0: []const u8 = "nt default is build_target_crt.bat.";
        bufferedWriterWrite(writer, t0);
    } else {
        var t1: []const u8 = "9x default is build_target_nocrt.bat.";
        bufferedWriterWrite(writer, t1);
    }
    var h1: []const u8 = "\nREM Win9x command.com redirects stdout only; no stream-merge redirection is used.\nREM Run from the emitted output directory.\ncall ";
    bufferedWriterWrite(writer, h1);
    if (crt) {
        var c0: []const u8 = "build_target_crt.bat\n";
        bufferedWriterWrite(writer, c0);
    } else {
        var c1: []const u8 = "build_target_nocrt.bat\n";
        bufferedWriterWrite(writer, c1);
    }
}

pub fn emitBuildOwcAliasBat(writer: *BufferedWriter, crt: bool) void {
    var h0: []const u8 = "@echo off\nREM Compatibility alias; ";
    bufferedWriterWrite(writer, h0);
    if (crt) {
        var t0: []const u8 = "nt default is build_owc_crt.bat.";
        bufferedWriterWrite(writer, t0);
    } else {
        var t1: []const u8 = "9x default is build_owc_nocrt.bat.";
        bufferedWriterWrite(writer, t1);
    }
    var h1: []const u8 = "\nREM Win9x command.com redirects stdout only; no stream-merge redirection is used.\nREM Run from the emitted output directory.\ncall ";
    bufferedWriterWrite(writer, h1);
    if (crt) {
        var c0: []const u8 = "build_owc_crt.bat\n";
        bufferedWriterWrite(writer, c0);
    } else {
        var c1: []const u8 = "build_owc_nocrt.bat\n";
        bufferedWriterWrite(writer, c1);
    }
}

pub fn emitBuildScripts(emitter: *C89Emitter, dir_path: []const u8, target_is_windows: bool, win_profile: WinProfile) void {
    var net_emitted = scriptNetEmitted(emitter);
    var fd0: usize = openSupportOutputFile(dir_path, "build_target.sh");
    var w0: BufferedWriter = bufferedWriterInitFd(fd0);
    emitBuildTargetSh(&w0, emitter, net_emitted, win_profile);
    bufferedWriterFlush(&w0);
    pal.fileClose(fd0);
    if (target_is_windows) {
        var fd1: usize = openSupportOutputFile(dir_path, "build_target_nocrt.bat");
        var w1: BufferedWriter = bufferedWriterInitFdCrlf(fd1);
        emitBuildTargetNocrtBat(&w1, emitter, net_emitted, win_profile);
        bufferedWriterFlush(&w1);
        pal.fileClose(fd1);
        var fd2: usize = openSupportOutputFile(dir_path, "build_target_crt.bat");
        var w2: BufferedWriter = bufferedWriterInitFdCrlf(fd2);
        emitBuildTargetCrtBat(&w2, emitter, net_emitted, win_profile);
        bufferedWriterFlush(&w2);
        pal.fileClose(fd2);
        var fd3: usize = openSupportOutputFile(dir_path, "build_owc_nocrt.bat");
        var w3: BufferedWriter = bufferedWriterInitFdCrlf(fd3);
        emitBuildOwcNocrtBat(&w3, emitter, net_emitted, win_profile);
        bufferedWriterFlush(&w3);
        pal.fileClose(fd3);
        var fd4: usize = openSupportOutputFile(dir_path, "build_owc_crt.bat");
        var w4: BufferedWriter = bufferedWriterInitFdCrlf(fd4);
        emitBuildOwcCrtBat(&w4, emitter, net_emitted, win_profile);
        bufferedWriterFlush(&w4);
        pal.fileClose(fd4);
        var fd5: usize = openSupportOutputFile(dir_path, "build_target.bat");
        var w5: BufferedWriter = bufferedWriterInitFdCrlf(fd5);
        emitBuildTargetAliasBat(&w5, win_profile == WinProfile.nt);
        bufferedWriterFlush(&w5);
        pal.fileClose(fd5);
        var fd6: usize = openSupportOutputFile(dir_path, "build_owc.bat");
        var w6: BufferedWriter = bufferedWriterInitFdCrlf(fd6);
        emitBuildOwcAliasBat(&w6, win_profile == WinProfile.nt);
        bufferedWriterFlush(&w6);
        pal.fileClose(fd6);
        var fd7: usize = openSupportOutputFile(dir_path, "build_mingw_crt.bat");
        var w7: BufferedWriter = bufferedWriterInitFdCrlf(fd7);
        emitBuildMingwCrtBat(&w7, emitter, net_emitted, win_profile);
        bufferedWriterFlush(&w7);
        pal.fileClose(fd7);
        var fd8: usize = openSupportOutputFile(dir_path, "build_mingw_nocrt.bat");
        var w8: BufferedWriter = bufferedWriterInitFdCrlf(fd8);
        emitBuildMingwNocrtBat(&w8, emitter, net_emitted, win_profile);
        bufferedWriterFlush(&w8);
        pal.fileClose(fd8);
    }
}


// Task 2b3 D3-3: shared def-result temp extraction for the result insts that
// nestDefTempId and dceResultPos have in common. Each caller adds its own
// extra arms so both keep their exact prior membership.
fn instSharedResultTemp(inst: lir_mod.LirInst) u32 {
    switch (inst) {
        .binary => |b| { return b.result; },
        .unary => |u| { return u.result; },
        .int_const => |ic| { return ic.result; },
        .float_const => |fc| { return fc.result; },
        .string_const => |sc| { return sc.result; },
        .null_const => |nc| { return nc.result; },
        .set_optional_null => |sn| { return sn.result; },
        .bool_const => |bc| { return bc.result; },
        .undefined_const => |uc| { return uc.result; },
        .poison_init => |pi| { return pi.result; },
        .enum_const => |ec| { return ec.result; },
        .int_cast => |ic| { return ic.result; },
        .float_cast => |fc| { return fc.result; },
        .ptr_cast => |pc| { return pc.result; },
        .int_to_float => |itf| { return itf.result; },
        .int_to_ptr => |itp| { return itp.result; },
        .ptr_to_int => |pti| { return pti.result; },
        .make_slice => |ms| { return ms.result; },
        .addr_of => |a| { return a.result; },
        .addr_of_field => |a| { return a.result; },
        .func_ref => |fr| { return fr.result; },
        .wrap_optional => |w| { return w.result; },
        .wrap_error_ok => |w| { return w.result; },
        .wrap_error_err => |w| { return w.result; },
        .unwrap_optional => |u| { return u.result; },
        .unwrap_optional_checked => |u| { return u.result; },
        .unwrap_optional_abi => |u| { return u.result; },
        .check_optional => |c| { return c.result; },
        .unwrap_error_payload => |u| { return u.result; },
        .unwrap_error_code => |u| { return u.result; },
        .check_error => |c| { return c.result; },
        .load => |l| { return l.result; },
        .load_field => |lf| { return lf.result; },
        .load_bitfield => |lb| { return lb.result; },
        .load_index => |li| { return li.result; },
        .load_local => |ll| { return ll.result; },
        .assign => |a| { return a.dst; },
        .assign_field => |a| { return a.base; },
        .assign_index => |a| { return a.base; },
        else => { return @intCast(u32, 0xFFFFFFFF); },
    }
}

// Task 2b3 D4-1: the repeated `if (temp < max_temp) { dp = tid_to_pos[temp];
// if (dp != INVALID) { written_type[dp] = T; written_flag[dp] = F; } }` guard.
fn writeTempType(written_type: [*]u32, written_flag: [*]u8, tid_to_pos: [*]u32, max_temp: u32, temp_id: u32, type_val: u32, flag: u8) void {
    if (temp_id >= max_temp) return;
    var dp = tid_to_pos[@intCast(usize, temp_id)];
    if (dp == @intCast(u32, 0xFFFFFFFF)) return;
    written_type[@intCast(usize, dp)] = type_val;
    written_flag[@intCast(usize, dp)] = flag;
}

// As writeTempType, but the written type is the result temp's own hoisted type.
fn writeTempTypeOwn(written_type: [*]u32, written_flag: [*]u8, tid_to_pos: [*]u32, max_temp: u32, temp_id: u32, lir_fn: *LirFunction, flag: u8) void {
    if (temp_id >= max_temp) return;
    var dp = tid_to_pos[@intCast(usize, temp_id)];
    if (dp == @intCast(u32, 0xFFFFFFFF)) return;
    written_type[@intCast(usize, dp)] = lir_fn.hoisted_temps.items[@intCast(usize, dp)].type_id;
    written_flag[@intCast(usize, dp)] = flag;
}

// The "source type via written_flag fallback" ladder shared by assign/binary/
// unary/store_local: use the recorded written type when flagged, else the
// hoisted temp's declared type at the same position.
fn writtenTempType(written_type: [*]u32, written_flag: [*]u8, lir_fn: *LirFunction, pos: u32) u32 {
    var wf = written_flag[@intCast(usize, pos)];
    if (wf != @intCast(u8, 0)) return written_type[@intCast(usize, pos)];
    return lir_fn.hoisted_temps.items[@intCast(usize, pos)].type_id;
}

// Task 2b3 D3-8: cast emission. `(ctype)mid<value>` rvalue and
// `dst = (ctype)mid<value>;` statement, byte-identical to the prior arms.
// ISO C forbids converting between function pointers and object pointers via a
// cast. Route those conversions through `unsigned int` (the frozen 32-bit
// pointer width) so -pedantic stays clean; the bit pattern is unchanged.
fn typeIsFnLike(emitter: *C89Emitter, tid: u32) bool {
    if (tid == @intCast(u32, 0) or tid == @intCast(u32, 0xFFFFFFFF)) return false;
    if (tid >= @intCast(u32, emitter.registry.types_len)) return false;
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    if (ty.kind == type_mod.TypeKind.fn_type) return true;
    if (ty.kind == type_mod.TypeKind.ptr_type) {
        var pp = emitter.registry.ptr_items[@intCast(usize, ty.payload_idx)];
        if (pp.base < @intCast(u32, emitter.registry.types_len)) {
            return emitter.registry.types_items[@intCast(usize, pp.base)].kind == type_mod.TypeKind.fn_type;
        }
    }
    return false;
}

fn typeIsObjPtr(emitter: *C89Emitter, tid: u32) bool {
    if (tid == @intCast(u32, 0) or tid == @intCast(u32, 0xFFFFFFFF)) return false;
    if (tid >= @intCast(u32, emitter.registry.types_len)) return false;
    var kind = emitter.registry.types_items[@intCast(usize, tid)].kind;
    if (kind != type_mod.TypeKind.ptr_type and kind != type_mod.TypeKind.many_ptr_type) return false;
    return !typeIsFnLike(emitter, tid);
}

fn castNeedsIntBridge(emitter: *C89Emitter, target_tid: u32, src_tid: u32) bool {
    if (typeIsFnLike(emitter, src_tid) and typeIsObjPtr(emitter, target_tid)) return true;
    if (typeIsFnLike(emitter, target_tid) and typeIsObjPtr(emitter, src_tid)) return true;
    return false;
}

fn emitCastRvalue(emitter: *C89Emitter, ctype: []const u8, src_temp: u32, depth: u32, mid: []const u8) void {
    var lp: []const u8 = "(";
    bufferedWriterWrite(&emitter.writer, lp);
    bufferedWriterWrite(&emitter.writer, ctype);
    var rp: []const u8 = ")";
    bufferedWriterWrite(&emitter.writer, rp);
    bufferedWriterWrite(&emitter.writer, mid);
    emitValueExpr(emitter, src_temp, depth);
}

fn emitCastStmt(emitter: *C89Emitter, dst_temp: u32, ctype: []const u8, src_temp: u32, mid: []const u8) void {
    var dst = resolveTempName(emitter, dst_temp);
    bufferedWriterWriteIndent(&emitter.writer, emitter.indent);
    bufferedWriterWrite(&emitter.writer, dst);
    var eq: []const u8 = " = ";
    bufferedWriterWrite(&emitter.writer, eq);
    emitCastRvalue(emitter, ctype, src_temp, @intCast(u32, 0), mid);
    var semi: []const u8 = ";\n";
    bufferedWriterWrite(&emitter.writer, semi);
}

// Task 2b3 D3-9: optional / error-union payload-void detection and field
// designators, shared by the wrap/unwrap arms.
fn errorUnionPayloadIsVoid(reg: *TypeRegistry, eu_tid: u32) u8 {
    var eu_ty = reg.types_items[@intCast(usize, eu_tid)];
    if (eu_ty.kind != TypeKind.error_union_type) return @intCast(u8, 0);
    var eu = reg.eu_items[@intCast(usize, eu_ty.payload_idx)];
    if (reg.types_items[@intCast(usize, eu.payload)].kind == TypeKind.void_type) return @intCast(u8, 1);
    return @intCast(u8, 0);
}

fn optionalPayloadIsVoid(reg: *TypeRegistry, opt_tid: u32) u8 {
    var op_ty = reg.types_items[@intCast(usize, opt_tid)];
    if (op_ty.kind != TypeKind.optional_type) return @intCast(u8, 0);
    var op = reg.opt_items[@intCast(usize, op_ty.payload_idx)];
    if (reg.types_items[@intCast(usize, op.payload)].kind == TypeKind.void_type) return @intCast(u8, 1);
    return @intCast(u8, 0);
}

// want_eu != 0 selects error-union payload, else optional payload.
fn tempPayloadIsVoid(emitter: *C89Emitter, temp_id: u32, want_eu: u8) u8 {
    var tid = getTempTypeByIndex(emitter, temp_id);
    if (tid == @intCast(u32, 0xFFFFFFFF)) return @intCast(u8, 0);
    if (want_eu != @intCast(u8, 0)) return errorUnionPayloadIsVoid(emitter.registry, tid);
    return optionalPayloadIsVoid(emitter.registry, tid);
}

fn writeEuPayloadField(writer: *BufferedWriter, base: []const u8) void {
    bufferedWriterWrite(writer, base);
    var s: []const u8 = ".data.payload";
    bufferedWriterWrite(writer, s);
}

fn writeEuErrField(writer: *BufferedWriter, base: []const u8) void {
    bufferedWriterWrite(writer, base);
    var s: []const u8 = ".data.err";
    bufferedWriterWrite(writer, s);
}

fn writeOptionalValueField(writer: *BufferedWriter, base: []const u8) void {
    bufferedWriterWrite(writer, base);
    var s: []const u8 = ".value";
    bufferedWriterWrite(writer, s);
}

