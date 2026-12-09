// std_pq_test.zig — Z98 std lib: committed PQ TLS test-vector registry.
//
// Contract (M4B PQ TLS plan, Task 0A): pure (no imports, no allocation, no
// algorithm code) | errors no | coroutine no. This module owns the committed
// KAT/downgrade/hybrid/root byte vectors shared by the PQ fixtures. Each entry
// is a `PqKat` record: a stable test name plus the raw `input` and `expected`
// byte slices. Accessors return `[]const PqKat` slices and are deterministic.
//
// This module is deliberately NOT re-exported from `sf/src/std.zig`: the
// baseline 17 re-exports stay unchanged, so the by-path count remains
// 85 = 73 + 11 + 1. Fixtures import it by module basename (`std_pq_test.zig`).
//
// Task 0A creates the registry with EMPTY slices. Later KAT tasks (SHAKE,
// ML-KEM, ML-DSA, SLH-DSA, hybrid, PQ roots) append their vectors to the
// matching `const` array in the SAME commit as their fixture; the plan's final
// gate asserts the populated accessors are non-empty. Empty slices are valid
// here, and no KAT name may be duplicated within a set.

pub const PqKat = struct {
    name: []const u8,
    input: []const u8,
    expected: []const u8,
};

// The registry is empty at Task 0A. A zero-length `[_]PqKat{}` emits a typeless
// `int` backing global in this compiler, so each set carries one unused slot
// and the accessors return a zero-length prefix. Later KAT tasks replace the
// slot with their vectors and return `[0..]`.
const EMPTY_KAT = PqKat{ .name = "", .input = "", .expected = "" };

const SHAKE_KATS = [_]PqKat{EMPTY_KAT};
const MLKEM_KATS = [_]PqKat{EMPTY_KAT};
const MLDSA_KATS = [_]PqKat{EMPTY_KAT};
const SLHDSA_KATS = [_]PqKat{EMPTY_KAT};
const HYBRID_KATS = [_]PqKat{EMPTY_KAT};

pub fn shakeKats() []const PqKat {
    return SHAKE_KATS[0..0];
}

pub fn mlkemKats() []const PqKat {
    return MLKEM_KATS[0..0];
}

pub fn mldsaKats() []const PqKat {
    return MLDSA_KATS[0..0];
}

pub fn slhdsaKats() []const PqKat {
    return SLHDSA_KATS[0..0];
}

pub fn hybridKats() []const PqKat {
    return HYBRID_KATS[0..0];
}
