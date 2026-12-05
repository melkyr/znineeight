#!/usr/bin/env bash
# check_win32_bindings.sh — P5-M2 Task 11g Win32 binding ownership gate.
#
# Spec: docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-design.md
#       §5 (shared-owner registry), §6/§7 (frozen local/deferred duplicates),
#       §11 (seed counts), §12 (gate contract), §14 (frozen contract), §15 (I2).
#
# usage: check_win32_bindings.sh [<src_dir>]
#
# This gate is pure shell over sf/src/std*.zig. It is deterministic: files are
# visited in LC_ALL=C order and every failure names the exact symbol/file.
#
# Checks, in order:
#   1. each §5 symbol has exactly one owner entry, in its designated module;
#   2. duplicate `pub extern` declarations keep identical canonical signatures,
#      except the §6/§7 frozen local duplicates; any unlisted duplicate fails;
#   3. CreateWindowExA is exactly the two §15.4 deferred shapes;
#   4. the §5.1 Shell_NotifyIconA injection is byte-for-byte the frozen string;
#   5. no new hand-written C prototype except §5.1 and std_net gethostname;
#   6. <shellapi.h> appears only in std_shell_pal.zig;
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
DeleteObject"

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

# Parse every `pub extern "cc" fn Name(params) ret;` into
#   <file>\t<name>\t<canonical signature>
EXTERN_RE='^[[:space:]]*pub[[:space:]]+extern[[:space:]]+"([^"]+)"[[:space:]]+fn[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*\((.*)\)[[:space:]]*([^;]+);[[:space:]]*$'
for f in "$SRC"/std*.zig; do
  base="$(basename "$f")"
  while IFS= read -r line; do
    if [[ "$line" =~ $EXTERN_RE ]]; then
      cc="${BASH_REMATCH[1]}"
      name="${BASH_REMATCH[2]}"
      params="${BASH_REMATCH[3]}"
      ret="${BASH_REMATCH[4]}"
      sig="$(canon_signature "$cc" "$params" "$ret")"
      printf '%s\t%s\t%s\n' "$base" "$name" "$sig" >> "$DECLS"
    fi
  done < "$f"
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

in_list() {
  local needle="$1" item
  for item in $2; do
    [ "$item" = "$needle" ] && return 0
  done
  return 1
}

# --- Check 1: §5 owner entries ---------------------------------------------
check_owner() {
  local file="$1" syms="$2" sym count owner
  for sym in $syms; do
    count="$(count_for "$sym")"
    [ "$count" -ge 1 ] || fail "§5 symbol '$sym' has no owner entry"
    owner="$(rows_for "$sym" | awk -F'\t' -v f="$file" '$1 == f { c++ } END { print c + 0 }')"
    [ "$owner" -eq 1 ] || fail "§5 symbol '$sym' must be declared once in $file (found $owner there, $count total)"
    [ "$count" -eq 1 ] || fail "§5 symbol '$sym' is declared in more than one owner module"
  done
}
check_owner "$WIN32_SHELL_FILE" "$SHELL_SYMBOLS"
check_owner "$WIN32_BASE_FILE" "$BASE_SYMBOLS"
check_owner "$WIN32_GDI_FILE" "$GDI_SYMBOLS"

# --- Check 2: duplicates keep one canonical signature, or are §6/§7 ---------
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
INJECTION='@cInclude("<std_os_prelude.h>\nstruct _NOTIFYICONDATAA;\nZ98_STDCALL int Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);");'
grep -Fxq "$INJECTION" "$SRC/$WIN32_SHELL_FILE" \
  || fail "§5.1 Shell_NotifyIconA injection drifted from the frozen form"

# --- Check 5: no new hand-written C prototype ------------------------------
CINCLUDE_RE='@cInclude\("([^"]*)"\)'
PLAIN_HEADER_RE='^<[^<>]+>$'
for f in "$SRC"/std*.zig; do
  base="$(basename "$f")"
  while IFS= read -r line; do
    [[ "$line" =~ $CINCLUDE_RE ]] || continue
    lit="${BASH_REMATCH[1]}"
    if [[ "$lit" =~ $PLAIN_HEADER_RE ]]; then
      continue
    fi
    if [ "$base" = "$WIN32_SHELL_FILE" ] && [[ "$lit" == *Shell_NotifyIconA* ]]; then
      continue
    fi
    if [ "$base" = "std_net.zig" ] && [[ "$lit" == *gethostname* ]]; then
      continue
    fi
    fail "new hand-written C prototype in $base: $line"
  done < "$f"
done

# --- Check 6: <shellapi.h> only in std_shell_pal.zig -----------------------
while IFS= read -r hit; do
  [ -z "$hit" ] && continue
  base="$(basename "$hit")"
  [ "$base" = "std_shell_pal.zig" ] || fail "<shellapi.h> appears outside std_shell_pal.zig: $hit"
done < <(grep -l '@cInclude("<shellapi.h>")' "$SRC"/std*.zig)

# --- Check 7: target-neutral owners require no Windows-only header ---------
WINDOWS_ONLY_HEADERS="windows.h shellapi.h winreg.h ddraw.h dsound.h mmsystem.h dinput.h"
for base in "$WIN32_SHELL_FILE" "$WIN32_BASE_FILE"; do
  for h in $WINDOWS_ONLY_HEADERS; do
    if grep -E '^[[:space:]]*@cInclude\(' "$SRC/$base" | grep -Fq "<$h>"; then
      fail "target-neutral owner $base requires Windows-only header <$h>"
    fi
  done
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

[ "$std_files" -eq 88 ] || fail "§11 count overflow: std files = $std_files (expected 88)"
[ "$std_star" -eq 87 ] || fail "§11 count overflow: std_*.zig = $std_star (expected 87)"
[ "$reexports" -eq 17 ] || fail "§11 count drift: std.zig re-exports = $reexports (expected 17)"
[ "$by_path" -eq 70 ] || fail "§11 count overflow: by-path modules = $by_path (expected 70)"
[ "$public_core" -eq 58 ] || fail "§11 count overflow: by-path public/core = $public_core (expected 58)"
[ "$pal_files" -eq 11 ] || fail "§11 count drift: *_pal modules = $pal_files (expected 11)"
[ "$data_files" -eq 1 ] || fail "§11 count drift: std_rootca_data modules = $data_files (expected 1)"

echo "BINDING GATE OK ($std_files std files; $by_path by-path = $public_core public/core + $pal_files PAL + $data_files data)"
exit 0
