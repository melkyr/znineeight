// Owner half of owc_extern_def_cross_xmod (C1).
//
// A Z98-owned `extern "c"` definition. Its original C symbol `zz` is emitted
// under its own name, so the calling module can reach it without a foreign
// header — and must not also declare it with a different convention.
pub extern "c" fn zz(x: i32) i32 {
    return x + 1;
}
