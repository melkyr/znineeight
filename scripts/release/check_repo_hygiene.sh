#!/usr/bin/env bash
# check_repo_hygiene.sh — enforce active doc disclaimers and bootstrap-ref ban.
#
# Modes:
#   --disclaimers      check canonical non-affiliation sentence coverage
#   --bootstrap-refs   check anchored root-token bootstrap-path references
#   --self-test        run temporary-fixture fail/pass self-tests
#   (no mode)          run both --disclaimers and --bootstrap-refs
# Exit: 0 pass, 1 violation/usage failure.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${HYGIENE_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"

usage() {
    cat <<'USAGE'
usage: scripts/release/check_repo_hygiene.sh [--disclaimers] [--bootstrap-refs]
       scripts/release/check_repo_hygiene.sh --self-test
No mode runs both checks. Exit 0 pass, 1 fail.
USAGE
}

RUN_DISCLAIMERS=0
RUN_REFS=0
SELF_TEST=0
if [ "$#" -eq 0 ]; then
    RUN_DISCLAIMERS=1
    RUN_REFS=1
fi
while [ "$#" -gt 0 ]; do
    case "$1" in
        --disclaimers) RUN_DISCLAIMERS=1 ;;
        --bootstrap-refs) RUN_REFS=1 ;;
        --self-test) SELF_TEST=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "check_repo_hygiene: unknown argument: $1" >&2; usage >&2; exit 1 ;;
    esac
    shift
done

if [ "$SELF_TEST" -eq 1 ]; then
    CANON='Z98 is an independent project and is not affiliated with the official Zig project.'
    SELFTEST_BASE="$(mktemp -d "${TMPDIR:-/tmp}/repo_hygiene_selftest.XXXXXX")" || exit 1
    SELFTEST_PASS=0
    SELFTEST_FAIL=0
    cleanup_selftest() { rm -rf "$SELFTEST_BASE"; }
    trap cleanup_selftest EXIT

    st_check() {
        local name="$1" want="$2" got="$3" out="$4" must_contain="${5:-}"
        if [ "$got" -eq "$want" ]; then
            if [ -n "$must_contain" ] && ! printf '%s\n' "$out" | grep -Fq "$must_contain"; then
                echo "SELFTEST FAIL: $name (output missing '$must_contain')"
                printf '%s\n' "$out" | sed 's/^/    /'
                SELFTEST_FAIL=$((SELFTEST_FAIL + 1))
                return
            fi
            echo "SELFTEST PASS: $name"
            SELFTEST_PASS=$((SELFTEST_PASS + 1))
        else
            echo "SELFTEST FAIL: $name (want rc=$want got rc=$got)"
            printf '%s\n' "$out" | sed 's/^/    /'
            SELFTEST_FAIL=$((SELFTEST_FAIL + 1))
        fi
    }

    st_run() {
        local root="$1"; shift
        HYGIENE_ROOT="$root" bash "$0" "$@" 2>&1
    }

    # 1. Missing disclaimer fails and names the offending doc.
    d="$SELFTEST_BASE/missing-disclaimer"; mkdir -p "$d"
    printf '# active doc without disclaimer\n' > "$d/README.md"
    out="$(st_run "$d" --disclaimers)"; rc=$?
    st_check "missing disclaimer fails" 1 "$rc" "$out" "README.md"

    # 2. Missing HTML README disclaimer fails (HTML README coverage).
    d="$SELFTEST_BASE/html-disclaimer"; mkdir -p "$d/docs/sf/manuals/pages/en" "$d/docs/sf/manuals/pages/root"
    printf '%s\n' "$CANON" > "$d/README.md"
    printf '<html><body>readme</body></html>\n' > "$d/docs/sf/manuals/pages/en/readme.html"
    printf '%s\n' "$CANON" > "$d/docs/sf/manuals/pages/root/readme.html"
    out="$(st_run "$d" --disclaimers)"; rc=$?
    st_check "missing HTML README disclaimer fails" 1 "$rc" "$out" "pages/en/readme.html"

    # 3. Disclaimer pass + exclusions + active HTML README inclusion + archive README inclusion.
    d="$SELFTEST_BASE/disclaimer-pass"; mkdir -p "$d/docs/sf/manuals/pages/en" "$d/docs/sf/manuals/pages/root" \
        "$d/archive/zig0/docs" "$d/docs/superpowers/plans" "$d/.superpowers" "$d/lin_bin" "$d/release/staging"
    printf '%s\n' "$CANON" > "$d/README.md"
    printf '%s\n' "$CANON" > "$d/docs/sf/manuals/pages/en/readme.html"
    printf '%s\n' "$CANON" > "$d/docs/sf/manuals/pages/root/readme.html"
    printf '%s\n' "$CANON" > "$d/archive/zig0/README.md"
    printf '# no disclaimer\n' > "$d/archive/zig0/docs/old.md"
    printf '# no disclaimer\n' > "$d/docs/superpowers/plans/historical.md"
    printf '# no disclaimer\n' > "$d/.superpowers/report.md"
    printf '# no disclaimer\n' > "$d/lin_bin/ignored.md"
    printf '# no disclaimer\n' > "$d/release/staging/tmp.md"
    out="$(st_run "$d" --disclaimers)"; rc=$?
    st_check "disclaimer pass + exclusions + HTML/archive README coverage" 0 "$rc" "$out"

    # 4. Forbidden root bootstrap path fails.
    d="$SELFTEST_BASE/forbidden-root"; mkdir -p "$d"
    printf 'gcc -Isrc/include src/bootstrap/bootstrap_all.cpp\n' > "$d/main.c"
    out="$(st_run "$d" --bootstrap-refs)"; rc=$?
    st_check "forbidden root bootstrap path fails" 1 "$rc" "$out" "main.c"

    # 5. Root-level test/ path fails.
    d="$SELFTEST_BASE/forbidden-test"; mkdir -p "$d"
    printf 'run test/root_fixture.zig\n' > "$d/run.sh"
    out="$(st_run "$d" --bootstrap-refs)"; rc=$?
    st_check "forbidden root test/ path fails" 1 "$rc" "$out" "run.sh"

    # 6. Allowed paths/identifiers/archive links/provenance allowlist pass; gate/audit self-excluded.
    d="$SELFTEST_BASE/allowed"; mkdir -p "$d/sf/src/include" "$d/scripts/release" "$d/docs/development"
    cat > "$d/allowed.c" <<'ALLOWED_EOF'
#include "sf/src/include/zig_runtime.h"
const char *a = "stdlib_test/foo";
const char *b = "examples/z98/foo/test/bar";
const char *c = "$OUT/test/bar";
const char *d = "https://example.test/fixture";
int __bootstrap_counter;
const char *e = "archive/zig0/src/bootstrap/foo";
const char *f = "archive/zig0/examples/zig0/bar";
const char *g = "archive/zig0/test/root_fixture.zig";
const char *h = "sf/src/tests/unit.zig";
ALLOWED_EOF
    printf '// TypeChecker::isLValueConst (src/bootstrap/type_checker.cpp:6470)\n' > "$d/sf/src/semantic_analyzer.zig"
    printf 'c89_mod.bufferedWriterWrite(writer, "   Copied from the zig0-oracle header (src/include/zig_runtime.h:96-185),\\n");\n' > "$d/sf/src/emit_support.zig"
    printf '/* Copied from the zig0-oracle header (src/include/zig_runtime.h:96-185), */\n' > "$d/sf/src/include/zig_runtime.c"
    printf '/* Copied from the zig0-oracle header (src/include/zig_runtime.h:96-185), */\n' > "$d/sf/src/include/zig_runtime.h"
    printf 'self-excluded src/bootstrap/ pipeline\n' > "$d/scripts/release/check_repo_hygiene.sh"
    printf 'self-excluded docs/reference/builtins.md\n' > "$d/docs/development/bootstrap-archive-audit.md"
    out="$(st_run "$d" --bootstrap-refs)"; rc=$?
    st_check "allowed sf/src/include, app-local test/, \$OUT/test, example.test, __bootstrap_*, archive/zig0 links, provenance pass" 0 "$rc" "$out"

    # 7. Provenance allowlist is not a file-wide bypass: non-provenance ref in same file fails.
    d="$SELFTEST_BASE/provenance-strict"; mkdir -p "$d/sf/src"
    printf 'const bad = "src/bootstrap/type_checker.cpp";\n' > "$d/sf/src/semantic_analyzer.zig"
    out="$(st_run "$d" --bootstrap-refs)"; rc=$?
    st_check "non-comment src/bootstrap ref still fails" 1 "$rc" "$out" "semantic_analyzer.zig"

    echo "SELFTEST SUMMARY: pass=$SELFTEST_PASS fail=$SELFTEST_FAIL"
    [ "$SELFTEST_FAIL" -eq 0 ]
    exit $?
fi

run_python_check() {
    local mode="$1"
    python3 - "$mode" "$REPO_ROOT" <<'PY'
import fnmatch
import os
import re
import subprocess
import sys

mode = sys.argv[1]
root = sys.argv[2]
CANON = "Z98 is an independent project and is not affiliated with the official Zig project."


def list_files(root):
    if os.path.isdir(os.path.join(root, ".git")):
        p = subprocess.run(
            ["git", "-C", root, "ls-files", "-z"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        if p.returncode != 0:
            sys.stderr.write(
                "check_repo_hygiene: git ls-files failed: "
                + p.stderr.decode("utf-8", "replace")
                + "\n"
            )
            sys.exit(1)
        return [x.decode("utf-8", "surrogateescape") for x in p.stdout.split(b"\0") if x]
    files = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if d != ".git")
        for name in sorted(filenames):
            full = os.path.join(dirpath, name)
            files.append(os.path.relpath(full, root).replace(os.sep, "/"))
    return sorted(files)


def is_historical(path):
    return (
        path.startswith("docs/superpowers/plans/")
        or path.startswith("docs/superpowers/specs/")
        or path.startswith("docs/superpowers/reviews/")
    )


def is_ignored_dir(path):
    return (
        path.startswith(".superpowers/")
        or path.startswith(".git/")
        or path.startswith("lin_bin/")
        or path.startswith("release/staging/")
    )


def disclaimer_candidate(path):
    if is_historical(path) or is_ignored_dir(path):
        return False
    if path.startswith("archive/"):
        return path == "archive/zig0/README.md"
    base = os.path.basename(path)
    low = base.lower()
    if fnmatch.fnmatch(low, "expected*.txt") or low.endswith(".golden"):
        return False
    if low.endswith(".md") or base.upper().startswith(("README", "NOTES")):
        return True
    return False


def read_text(path):
    try:
        with open(path, "rb") as fh:
            data = fh.read()
    except OSError:
        return None
    if b"\x00" in data:
        return None
    return data.decode("utf-8", "replace")


def check_disclaimers(files):
    missing = []
    checked = 0
    for rel in files:
        if not disclaimer_candidate(rel):
            continue
        text = read_text(os.path.join(root, rel))
        if text is None:
            continue
        checked += 1
        if CANON not in text:
            missing.append(rel)
            print("MISSING DISCLAIMER: " + rel)
    if missing:
        print(f"DISCLAIMER CHECK FAILED: {len(missing)} missing of {checked} active doc(s)")
        return 1
    print(f"DISCLAIMER CHECK OK: {checked} active doc(s) contain canonical sentence")
    return 0


BOUNDARY = r"""[\s"'`(\[{}=,;:<>|*!-]"""
TEST_BOUNDARY = r"""[\s"'`(\[{}=,;:<>|*!]"""
PREFIX = r"(?:^|" + BOUNDARY + r")(?:(?:/workspace/znineeight/)|(?:-[Ii])|(?:/[Ii]))?(?:\./)?"
TEST_PREFIX = r"(?:^|" + TEST_BOUNDARY + r")(?:(?:/workspace/znineeight/)|(?:-[Ii])|(?:/[Ii]))?(?:\./)?"

DIR_TOKENS = [
    ("src/bootstrap/", "src/bootstrap"),
    ("src/include/", "src/include"),
    ("src/runtime/", "src/runtime"),
    ("examples/zig0/", "examples/zig0"),
    ("tdocs/", "tdocs"),
    ("docs/design/", "docs/design"),
]
RULES = []
for label, token in DIR_TOKENS:
    RULES.append(
        (label, re.compile(PREFIX + re.escape(token) + r"(?=/|$|[^A-Za-z0-9_-])"))
    )
RULES.append(("test/", re.compile(TEST_PREFIX + r"test/")))

BOOTSTRAP_REF_FILES = [
    "builtins.md",
    "c89_emission.md",
    "compilation_model.md",
    "cross_compatibility_tests.md",
    "function_signatures_c89.md",
    "generic_functions_c89.md",
    "multi_file_considerations.md",
    "name_collision_rules.md",
    "name_mangling.md",
    "runtime_api.md",
    "template_instantiation_detection.md",
    "z98_bootstrap_manual.md",
    "RELEASENOTES_0.12.1.md",
]
RULES.append(
    (
        "docs/reference/<bootstrap doc>",
        re.compile(
            PREFIX
            + r"docs/reference/(?:"
            + "|".join(re.escape(x) for x in BOOTSTRAP_REF_FILES)
            + r")(?![A-Za-z0-9_/-])"
        ),
    )
)
for token in (
    "README_zig0_bootstrap.md",
    "docs/Building.md",
    "sf/docs/zig0_bootstrap_manual.md",
):
    RULES.append(
        (token, re.compile(PREFIX + re.escape(token) + r"(?![A-Za-z0-9_/-])"))
    )

HINTS = [
    "src/bootstrap",
    "src/include",
    "src/runtime",
    "examples/zig0",
    "tdocs/",
    "docs/design",
    "test/",
    "docs/reference/",
    "README_zig0_bootstrap.md",
    "docs/Building.md",
    "sf/docs/zig0_bootstrap_manual.md",
]
HINT_RE = re.compile("|".join(re.escape(h) for h in HINTS))


def excluded_ref(path):
    if path.startswith("archive/"):
        return True
    if is_historical(path) or is_ignored_dir(path):
        return True
    if path == "scripts/release/check_repo_hygiene.sh":
        return True
    if path == "docs/development/bootstrap-archive-audit.md":
        return True
    return False


def allowlisted(rel, line, token_label):
    stripped = line.strip()
    if rel == "sf/src/semantic_analyzer.zig":
        return (
            token_label == "src/bootstrap/"
            and stripped.startswith("//")
            and "src/bootstrap/type_checker.cpp" in line
        )
    if rel == "sf/src/emit_support.zig":
        return (
            token_label == "src/include/"
            and "zig0-oracle header (src/include/zig_runtime.h:96-185)" in line
        )
    if rel in ("sf/src/include/zig_runtime.c", "sf/src/include/zig_runtime.h"):
        return (
            token_label == "src/include/"
            and "Copied from the zig0-oracle header (src/include/zig_runtime.h:96-185)" in line
        )
    return False


def check_refs(files):
    violations = 0
    examined = 0
    for rel in files:
        if excluded_ref(rel):
            continue
        full = os.path.join(root, rel)
        if not os.path.isfile(full):
            continue
        text = read_text(full)
        if text is None:
            continue
        examined += 1
        if not HINT_RE.search(text):
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            matched = set()
            for label, rx in RULES:
                if rx.search(line) is None:
                    continue
                if allowlisted(rel, line, label):
                    continue
                matched.add(label)
            for label in sorted(matched):
                violations += 1
                snippet = line.strip()
                if len(snippet) > 240:
                    snippet = snippet[:240] + "..."
                print(f"BOOTSTRAP REF: {rel}:{lineno}: {label}: {snippet}")
    if violations:
        print(f"BOOTSTRAP REF CHECK FAILED: {violations} violation(s)")
        return 1
    print(f"BOOTSTRAP REF CHECK OK: 0 violations across {examined} active file(s)")
    return 0


files = list_files(root)
if mode == "disclaimers":
    sys.exit(check_disclaimers(files))
if mode == "bootstrap-refs":
    sys.exit(check_refs(files))
sys.stderr.write(f"check_repo_hygiene: unknown mode: {mode}\n")
sys.exit(1)
PY
}

rc=0
if [ "$RUN_DISCLAIMERS" -eq 1 ]; then
    run_python_check disclaimers || rc=1
fi
if [ "$RUN_REFS" -eq 1 ]; then
    run_python_check bootstrap-refs || rc=1
fi
exit "$rc"
