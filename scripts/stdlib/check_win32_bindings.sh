#!/usr/bin/env bash
# check_win32_bindings.sh — P5-M2 Task 11g Win32 binding ownership gate.
#
# Spec: docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-design.md
#       §5 (shared-owner registry), §6/§7 (frozen local/deferred duplicates),
#       §11 (seed counts), §12 (gate contract), §14 (frozen contract), §15 (I2).
#
# usage: check_win32_bindings.sh [<src_dir>]
#
# This gate is pure shell (bash + awk) over sf/src/std*.zig. It is deterministic:
# files are visited in LC_ALL=C order and every failure names the exact symbol/file.
#
# Checks, in order:
#   1. each §5 symbol has exactly one pinned `pub extern` owner entry;
#   2. duplicate externs (pub and private) keep identical canonical signatures,
#      except the §6/§7 frozen local duplicates; any unlisted duplicate fails;
#   3. CreateWindowExA is exactly the two §15.4 deferred shapes;
#   4. the §5.1 Shell_NotifyIconA injection is byte-for-byte the frozen string
#      (on _WIN32 it includes <shellapi.h> first and keeps the fallback
#      prototype only in the #else branch);
#   5. no new hand-written C prototype except §5.1 and std_net gethostname;
#   6. <shellapi.h> appears only in std_shell_pal.zig or the frozen §5.1
#      shell injection;
#   7. target-neutral owners (shell/base) require no Windows-only header;
#   8. no std_win32_ddraw/audio/input modules and no §11 count overflow.
set -uo pipefail
export LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SRC="${1:-$ROOT/sf/src}"

[ -d "$SRC" ] || { echo "BINDING GATE FAILED: source dir '$SRC' not found" >&2; exit 1; }

fail() {
  echo "BINDING GATE FAILED: $*" >&2
  exit 1
}

TMP="$(mktemp -d /tmp/z98-bindings.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
DECLS="$TMP/decls.tsv"
: > "$DECLS"

# --- §5 shared-owner registry ----------------------------------------------
WIN32_SHELL_FILE="std_win32_shell.zig"
WIN32_BASE_FILE="std_win32_base.zig"
WIN32_GDI_FILE="std_win32_gdi.zig"

SHELL_SYMBOLS="Shell_NotifyIconA ShellExecuteA RegCreateKeyExA RegSetValueExA
RegOpenKeyExA RegDeleteValueA RegCloseKey LoadIconA FindWindowA GetCursorPos
CreatePopupMenu AppendMenuA TrackPopupMenu DestroyMenu SetTimer OpenClipboard
EmptyClipboard SetClipboardData GetClipboardData CloseClipboard GlobalAlloc
GlobalLock GlobalUnlock GlobalFree GlobalSize"

BASE_SYMBOLS="GetTickCount GetStdHandle"

GDI_SYMBOLS="GetDC ReleaseDC CreateCompatibleDC SelectObject BitBlt DeleteDC
DeleteObject ScrollDC"
# Frozen §5 canonical signatures: the single pub owner must match exactly.
declare -A EXPECTED_SIG=(
  [Shell_NotifyIconA]='stdcall|u32,*void|i32'
  [ShellExecuteA]='stdcall|*void,[*]const u8,[*]const u8,[*]const u8,[*]const u8,i32|*void'
  [RegCreateKeyExA]='stdcall|*void,[*]const u8,u32,*void,u32,u32,*void,*void,*u32|i32'
  [RegSetValueExA]='stdcall|*void,[*]const u8,u32,u32,[*]const u8,u32|i32'
  [RegOpenKeyExA]='stdcall|*void,[*]const u8,u32,u32,*void|i32'
  [RegDeleteValueA]='stdcall|*void,[*]const u8|i32'
  [RegCloseKey]='stdcall|*void|i32'
  [LoadIconA]='stdcall|*void,*void|*void'
  [FindWindowA]='stdcall|[*]const u8,[*]const u8|*void'
  [GetCursorPos]='stdcall|*void|i32'
  [CreatePopupMenu]='stdcall||*void'
  [AppendMenuA]='stdcall|*void,u32,u32,[*]const u8|i32'
  [TrackPopupMenu]='stdcall|*void,u32,i32,i32,i32,*void,*void|i32'
  [DestroyMenu]='stdcall|*void|i32'
  [SetTimer]='stdcall|*void,u32,u32,*void|u32'
  [OpenClipboard]='stdcall|*void|i32'
  [EmptyClipboard]='stdcall||i32'
  [SetClipboardData]='stdcall|u32,*void|*void'
  [GetClipboardData]='stdcall|u32|*void'
  [CloseClipboard]='stdcall||i32'
  [GlobalAlloc]='stdcall|u32,u32|*void'
  [GlobalLock]='stdcall|*void|*void'
  [GlobalUnlock]='stdcall|*void|i32'
  [GlobalFree]='stdcall|*void|*void'
  [GlobalSize]='stdcall|*void|u32'
  [GetTickCount]='stdcall||u32'
  [GetStdHandle]='stdcall|i32|*void'
  [GetDC]='stdcall|*void|*void'
  [ReleaseDC]='stdcall|*void,*void|i32'
  [CreateCompatibleDC]='stdcall|*void|*void'
  [SelectObject]='stdcall|*void,*void|*void'
  [BitBlt]='stdcall|*void,i32,i32,i32,i32,*void,i32,i32,u32|i32'
  [DeleteDC]='stdcall|*void|i32'
  [DeleteObject]='stdcall|*void|i32'
  [ScrollDC]='stdcall|*void,i32,i32,*void,*void,*void,*void|i32'
)


# --- §6/§7 frozen local/deferred duplicates --------------------------------
# These may be declared in more than one PAL, but only with one identical
# canonical signature. CreateWindowExA is handled separately as the named pair.
DEFERRED_SYMBOLS="LoadLibraryA GetProcAddress FreeLibrary GetModuleHandleA
CloseHandle GetModuleFileNameA QueryPerformanceCounter QueryPerformanceFrequency
RegisterClassA DefWindowProcA DestroyWindow UnregisterClassA TranslateMessage
DispatchMessageA PostQuitMessage SetForegroundWindow ShowWindow UpdateWindow
LoadCursorA PeekMessageA GetClientRect ClientToScreen AdjustWindowRect
SetWindowPos IsWindow PostMessageA
open close __errno_location fork execv waitpid ptrace getpid kill dup2 read
write syscall fsync unlink rename access stat fstat opendir readdir closedir
gettimeofday settimeofday mmap mprotect munmap"

# Canonical forms ignore parameter names and keep only calling convention,
# parameter types, and return type.
canon_signature() {
  local cc="$1" params="$2" ret="$3" out="" p t
  params="${params#"${params%%[![:space:]]*}"}"
  params="${params%"${params##*[![:space:]]}"}"
  if [ -n "$params" ]; then
    local -a parts=()
    IFS=',' read -r -a parts <<< "$params"
    for p in "${parts[@]}"; do
      p="${p#"${p%%[![:space:]]*}"}"
      p="${p%"${p##*[![:space:]]}"}"
      case "$p" in
        *:*) t="${p#*:}" ;;
        *)   t="$p" ;;
      esac
      t="${t#"${t%%[![:space:]]*}"}"
      t="${t%"${t##*[![:space:]]}"}"
      if [ -z "$out" ]; then out="$t"; else out="$out,$t"; fi
    done
  fi
  ret="${ret#"${ret%%[![:space:]]*}"}"
  ret="${ret%"${ret##*[![:space:]]}"}"
  printf '%s|%s|%s' "$cc" "$out" "$ret"
}

# Join each extern declaration (single- or multi-line) into one record:
#   <start-line>\t<joined declaration text>
# A declaration ends at ';'. An `extern ... fn Name(...) { ... }` definition is
# skipped at its first '{'. Line comments are stripped so commented forms do not
# create phantom declarations.
join_extern_decls() {
  awk '
    {
      line=$0
      sub(/\/\/.*/, "", line)
      if (!in_decl) {
        if (line ~ /(^|[^A-Za-z0-9_])extern([^A-Za-z0-9_]|$)/) {
          in_decl=1; buf=line; start=NR
        }
      } else {
        buf = buf " " line
      }
      if (in_decl) {
        if (index(buf,"{") > 0) { in_decl=0; buf=""; next }
        if (index(buf,";") > 0) {
          print start "\t" buf
          in_decl=0; buf=""
        }
      }
    }
  ' "$1"
}

# Parse every extern declaration (pub or private, single- or multi-line) into
#   <file>\t<name>\t<canonical signature>\t<pub 0|1>\t<start line>
# The bare `extern fn` form defaults to cdecl (language spec §7.2).
EXTERN_CC_RE='(^|[^A-Za-z0-9_])extern[[:space:]]+"([^"]+)"[[:space:]]+fn[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*\('
EXTERN_BARE_RE='(^|[^A-Za-z0-9_])extern[[:space:]]+fn[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*\('
PUB_RE='(^|[^A-Za-z0-9_])pub([^A-Za-z0-9_]|$)'
for f in "$SRC"/std*.zig; do
  base="$(basename "$f")"
  while IFS=$'\t' read -r start text; do
    [ -n "$text" ] || continue
    if [[ "$text" =~ $EXTERN_CC_RE ]]; then
      cc="${BASH_REMATCH[2]}"
      name="${BASH_REMATCH[3]}"
      matched="${BASH_REMATCH[0]}"
    elif [[ "$text" =~ $EXTERN_BARE_RE ]]; then
      cc="c"
      name="${BASH_REMATCH[2]}"
      matched="${BASH_REMATCH[0]}"
    else
      continue
    fi
    prefix="${text%%"$matched"*}"
    pub=0
    [[ "$prefix" =~ $PUB_RE ]] && pub=1
    params_start=$((${#prefix} + ${#matched}))
    rest="${text:$params_start}"
    depth=1
    i=0
    close=-1
    n=${#rest}
    while [ "$i" -lt "$n" ]; do
      c="${rest:$i:1}"
      if [ "$c" = "(" ]; then
        depth=$((depth + 1))
      elif [ "$c" = ")" ]; then
        depth=$((depth - 1))
        if [ "$depth" -eq 0 ]; then close=$i; break; fi
      fi
      i=$((i + 1))
    done
    [ "$close" -ge 0 ] || continue
    params="${rest:0:$close}"
    after="${rest:$((close + 1))}"
    ret="${after%%;*}"
    sig="$(canon_signature "$cc" "$params" "$ret")"
    printf '%s\t%s\t%s\t%s\t%s\n' "$base" "$name" "$sig" "$pub" "$start" >> "$DECLS"
  done < <(join_extern_decls "$f")
done

# All declaration rows for a symbol, as "<file>\t<sig>" lines.
rows_for() {
  local want="$1"
  awk -F'\t' -v n="$want" '$2 == n { print $1 "\t" $3 }' "$DECLS"
}

count_for() {
  local want="$1"
  awk -F'\t' -v n="$want" '$2 == n { c++ } END { print c + 0 }' "$DECLS"
}

# Owner rows are the `pub extern` declarations only; private externs are local.
pub_rows_for() {
  local want="$1"
  awk -F'\t' -v n="$want" '$2 == n && $4 == 1 { print $1 "\t" $3 }' "$DECLS"
}

pub_count_for() {
  local want="$1"
  awk -F'\t' -v n="$want" '$2 == n && $4 == 1 { c++ } END { print c + 0 }' "$DECLS"
}

in_list() {
  local needle="$1" item
  for item in $2; do
    [ "$item" = "$needle" ] && return 0
  done
  return 1
}

# --- Check 1: §5 owner entries ---------------------------------------------
check_owner() {
  local file="$1" syms="$2" sym total pubcount owner sig want
  for sym in $syms; do
    total="$(count_for "$sym")"
    [ "$total" -ge 1 ] || fail "§5 symbol '$sym' has no owner entry"
    pubcount="$(pub_count_for "$sym")"
    [ "$pubcount" -ge 1 ] || fail "§5 symbol '$sym' has no pub owner entry"
    owner="$(pub_rows_for "$sym" | awk -F'\t' -v f="$file" '$1 == f { c++ } END { print c + 0 }')"
    [ "$owner" -eq 1 ] || fail "§5 symbol '$sym' must be declared pub exactly once in $file (found $owner there, $total total, $pubcount pub)"
    [ "$total" -eq 1 ] || fail "§5 symbol '$sym' must have exactly one declaration (found $total; shared owner is unique)"
    sig="$(pub_rows_for "$sym" | awk -F'\t' '{ print $2 }')"
    want="${EXPECTED_SIG[$sym]:-}"
    [ -n "$want" ] || fail "internal: no pinned signature for §5 symbol '$sym'"
    [ "$sig" = "$want" ] || fail "§5 symbol '$sym' signature drifted: got '$sig', expected '$want'"
  done
}
check_owner "$WIN32_SHELL_FILE" "$SHELL_SYMBOLS"
check_owner "$WIN32_BASE_FILE" "$BASE_SYMBOLS"
check_owner "$WIN32_GDI_FILE" "$GDI_SYMBOLS"

# --- Check 2: duplicates keep one canonical signature, or are §6/§7 ---------
# Check 2 covers every extern declaration (pub and private) so private duplicates
# such as std_net's __errno_location are not invisible; unique private externs
# are local, not owners. Check 3 handles the CreateWindowExA named pair.
# --- Check 3: CreateWindowExA is exactly the two named shapes --------------
CWEA_RESIDENT='stdcall|u32,[*]const u8,[*]const u8,u32,i32,i32,i32,i32,*void,*void,*void,*void|*void'
CWEA_VOID='stdcall|u32,*void,*void,u32,i32,i32,i32,i32,*void,*void,*void,*void|*void'

names="$(awk -F'\t' '{ print $2 }' "$DECLS" | sort -u)"
for name in $names; do
  count="$(count_for "$name")"
  [ "$count" -gt 1 ] || continue

  if [ "$name" = "CreateWindowExA" ]; then
    rows="$(rows_for "$name")"
    total="$(printf '%s\n' "$rows" | grep -c . || true)"
    resident="$(printf '%s\n' "$rows" | awk -F'\t' -v f="std_resident_pal.zig" '$1 == f { print $2 }')"
    gfx="$(printf '%s\n' "$rows" | awk -F'\t' -v f="std_gfx_pal.zig" '$1 == f { print $2 }')"
    ddraw="$(printf '%s\n' "$rows" | awk -F'\t' -v f="std_ddraw_pal.zig" '$1 == f { print $2 }')"
    [ "$total" -eq 3 ] || fail "CreateWindowExA must be declared in exactly resident+gfx+ddraw, not $total declarations"
    [ "$resident" = "$CWEA_RESIDENT" ] || fail "CreateWindowExA resident shape drifted: $resident"
    [ "$gfx" = "$CWEA_VOID" ] || fail "CreateWindowExA gfx shape drifted: $gfx"
    [ "$ddraw" = "$CWEA_VOID" ] || fail "CreateWindowExA ddraw shape drifted: $ddraw"
    while IFS=$'\t' read -r dfile dsig; do
      [ -z "$dfile" ] && continue
      case "$dsig" in
        "$CWEA_RESIDENT"|"$CWEA_VOID") ;;
        *) fail "CreateWindowExA has a third shape in $dfile: $dsig" ;;
      esac
    done <<< "$rows"
    continue
  fi

  if in_list "$name" "$DEFERRED_SYMBOLS"; then
    uniq_sigs="$(rows_for "$name" | awk -F'\t' '{ print $2 }' | sort -u | grep -c . || true)"
    [ "$uniq_sigs" -eq 1 ] || fail "deferred symbol '$name' has incompatible canonical signatures"
  else
    fail "unlisted duplicate owner for '$name' (not in §5 and not a §6/§7 deferred symbol)"
  fi
done

# --- Check 4: §5.1 injection drift -----------------------------------------
# Task 1F: on _WIN32 the injection must order <shellapi.h> before any
# declaration and keep the hand prototype only in the non-Windows fallback.
INJECTION_LITERAL='<std_os_prelude.h>\n#ifdef _WIN32\n#include <shellapi.h>\n#else\nstruct _NOTIFYICONDATAA;\nint Z98_STDCALL Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);\n#endif'
GETHOSTNAME_LITERAL='<std_os_prelude.h>\n#ifdef _WIN32\nint Z98_STDCALL gethostname(char*, int);\n#else\nint gethostname(char*, int);\n#endif'
INJECTION="@cInclude(\"$INJECTION_LITERAL\");"
grep -Fxq "$INJECTION" "$SRC/$WIN32_SHELL_FILE" \
  || fail "§5.1 Shell_NotifyIconA injection drifted from the frozen form"
GETHOSTNAME_INJECTION="@cInclude(\"$GETHOSTNAME_LITERAL\");"
grep -Fxq "$GETHOSTNAME_INJECTION" "$SRC/std_net.zig" \
  || fail "std_net gethostname injection drifted from the frozen form"

# Collect every @cInclude occurrence, joined across lines so a wrapped call or
# `const _ = @cInclude(...)` cannot hide. Line comments are stripped first.
CINCLUDE_RE='@cInclude[[:space:]]*\([[:space:]]*"([^"]*)"[[:space:]]*\)'
PLAIN_HEADER_RE='^<([^<>]+)>$'
include_matches() {
  awk '{ line=$0; sub(/\/\/.*/, "", line); printf "%s ", line }' "$1" \
    | grep -oE '@cInclude[[:space:]]*\([[:space:]]*"[^"]*"[[:space:]]*\)' || true
}

# --- Check 5: no new hand-written C prototype ------------------------------
for f in "$SRC"/std*.zig; do
  base="$(basename "$f")"
  while IFS= read -r incl; do
    [ -n "$incl" ] || continue
    [[ "$incl" =~ $CINCLUDE_RE ]] || continue
    lit="${BASH_REMATCH[1]}"
    if [[ "$lit" =~ $PLAIN_HEADER_RE ]]; then continue; fi
    if [ "$base" = "$WIN32_SHELL_FILE" ] && [ "$lit" = "$INJECTION_LITERAL" ]; then continue; fi
    if [ "$base" = "std_net.zig" ] && [ "$lit" = "$GETHOSTNAME_LITERAL" ]; then continue; fi
    fail "new hand-written C prototype in $base: $incl"
  done < <(include_matches "$f")
done

# --- Check 6: <shellapi.h> only in std_shell_pal.zig or the frozen injection -
# Task 1F moves the authoritative include into the §5.1 shell injection on
# _WIN32, so the frozen injection is the one additional allowed site. Any other
# <shellapi.h> in a non-shell-pal file still fails.
for f in "$SRC"/std*.zig; do
  base="$(basename "$f")"
  while IFS= read -r incl; do
    [ -n "$incl" ] || continue
    [[ "$incl" =~ $CINCLUDE_RE ]] || continue
    lit="${BASH_REMATCH[1]}"
    if [[ "$lit" == *"<shellapi.h>"* ]] && [ "$base" != "std_shell_pal.zig" ]; then
      if [ "$base" = "$WIN32_SHELL_FILE" ] && [ "$lit" = "$INJECTION_LITERAL" ]; then continue; fi
      fail "<shellapi.h> appears outside std_shell_pal.zig or the frozen §5.1 injection: $base: $incl"
    fi
  done < <(include_matches "$f")
done

# --- Check 7: target-neutral owners require no Windows-only header ---------
# Allow only the frozen shell injection and the neutral std_os_prelude.h.
# Any other @cInclude in a target-neutral owner fails, regardless of where the
# call appears (`const _ = @cInclude(...)` included) or which Windows header it
# names, so a denylist cannot be bypassed with a new Windows header spelling.
NEUTRAL_HEADERS="std_os_prelude.h"
for base in "$WIN32_SHELL_FILE" "$WIN32_BASE_FILE"; do
  while IFS= read -r incl; do
    [ -n "$incl" ] || continue
    [[ "$incl" =~ $CINCLUDE_RE ]] || continue
    lit="${BASH_REMATCH[1]}"
    if [ "$base" = "$WIN32_SHELL_FILE" ] && [ "$lit" = "$INJECTION_LITERAL" ]; then continue; fi
    if [[ "$lit" =~ $PLAIN_HEADER_RE ]]; then
      hdr="${BASH_REMATCH[1]}"
      case " $NEUTRAL_HEADERS " in
        *" $hdr "*) continue ;;
      esac
      fail "target-neutral owner $base requires non-neutral header <$hdr>"
    fi
    fail "target-neutral owner $base has non-header @cInclude payload: $incl"
  done < <(include_matches "$SRC/$base")
done

# --- Check 8: NO-GO modules and §11 count contract -------------------------
for m in std_win32_ddraw std_win32_audio std_win32_input; do
  [ ! -e "$SRC/$m.zig" ] || fail "NO-GO shared module '$m.zig' exists"
done

std_files="$(ls "$SRC"/std.zig "$SRC"/std_*.zig | wc -l | tr -d ' ')"
std_star="$(ls "$SRC"/std_*.zig | wc -l | tr -d ' ')"
pal_files="$(ls "$SRC"/std_*_pal.zig | wc -l | tr -d ' ')"
data_files=0
[ -f "$SRC/std_rootca_data.zig" ] && data_files=1
reexports="$(grep -cE '^pub const [A-Za-z0-9_]+ = @import\("std_[A-Za-z0-9_]+\.zig"\);' "$SRC/std.zig")"
by_path=$((std_star - reexports))
public_core=$((by_path - pal_files - data_files))

# S10 freeze gate-count ruling: baseline 122 -> 130 accounts only for the
# eight plan-authorized P5M5 new modules (std_xml, std_flow, std_html,
# std_ui_keys, std_dav, std_ws, std_rss, std_epub); no other count changes.
# DDraw C1 adds std_cell (no re-export): 130 -> 131 std files, 129 -> 130
# std_*.zig, 112 -> 113 by-path, 94 -> 95 public/core.
# DDraw C2 adds std_present (no re-export): 131 -> 132 std files, 130 -> 131
# std_*.zig, 113 -> 114 by-path, 95 -> 96 public/core.
# DDraw D1 adds std_gfx_d3d7_pal: 132 -> 133 std files, 131 -> 132 std_*.zig,
# 114 -> 115 by-path, 96 public/core, 17 -> 18 PAL modules.
# Expected: std files 133, std_*.zig 132, reexports 17, by-path 115,
# public/core 96, PAL modules 18, data modules 1.
[ "$std_files" -eq 133 ] || fail "§11 count overflow: std files = $std_files (expected 133)"
[ "$std_star" -eq 132 ] || fail "§11 count overflow: std_*.zig = $std_star (expected 132)"
[ "$reexports" -eq 17 ] || fail "§11 count drift: std.zig re-exports = $reexports (expected 17)"
[ "$by_path" -eq 115 ] || fail "§11 count overflow: by-path modules = $by_path (expected 115)"
[ "$public_core" -eq 96 ] || fail "§11 count overflow: by-path public/core = $public_core (expected 96)"
[ "$pal_files" -eq 18 ] || fail "§11 count drift: *_pal modules = $pal_files (expected 18)"
[ "$data_files" -eq 1 ] || fail "§11 count drift: std_rootca_data modules = $data_files (expected 1)"

echo "BINDING GATE OK ($std_files std files; $by_path by-path = $public_core public/core + $pal_files PAL + $data_files data)"
exit 0
