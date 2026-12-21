> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# UI — `std_ui`

| | |
|---|---|
| **Modules** | `std_ui`, `std_ui_keys` (uses `std_cell`, `std_present`) |
| **Layers** | **GUI** (outside L0–L6) — cell-native widgets, layout, focus, input, and a front/back dirty diff |
| **Import (by path)** | `const std_ui = @import("std_ui");` / `const std_ui_keys = @import("std_ui_keys");` |
| **Platform** | Any target; renderer-agnostic through the `UiBackend` seam |

## Module overview

`std_ui` is the renderer-agnostic widget layer for the Phase 5 native clients.
It never touches GDI, DirectDraw, or Win32: widgets paint semantic-token cells
into an internal back buffer and the app-common adapter (`UiBackend`) presents
the changed runs. The app declares widgets and handles commands; it does not
compute layout or hit-testing.

`Cell` is an alias of `std_cell.Cell` (same four-byte field layout). The diff,
run coalescing, scroll ghost shift, fill helper, and cell/token dumps use
`std_cell` views and helpers over the `Ui` front/back buffers. The legacy
`std_ui` blank convention is preserved: untouched or exposed-scroll cells keep
`ch=0, fg=0, bg=0, attr=0` rather than being normalized to `' '`.

All state is fixed and inline: at most 64 widgets, 64 widget states, and a
100×40 front/back grid bounded by `UI_MAX_CELLS` (4000 cells). There is no
allocation after `uiInit`.
Resize clamps to the 80×25 floor and 100×40 ceiling. `fg`/`bg` are
`ThemeToken` values (`surface`=0 … `attention`=14, reserved `bright`=15), not
palette indices; `Cell.attr` stays 0. `themeTokenValid(token)` (range
`0..THEME_TOKEN_COUNT-1` = `0..15`) must pass before a backend touches the
palette; `bright` is range-valid but reserved and never emitted by app chrome.

## Quick start

```zig
const std = @import("std");
const std_ui = @import("std_ui");

var ui: std_ui.Ui = undefined;

pub fn main() void {
    // Fill in a UiBackend adapter and a Widget table, then:
    // std_ui.uiInit(&ui, backend, &arena, widgets);
    // std_ui.uiLayout(&ui);
    // var ev: std_ui.UiEvent = ...;
    // _ = std_ui.uiHandle(&ui, &ev);
    // _ = std_ui.uiDraw(&ui, ev.now_ms);
}
```

## API

- `uiInit(ui, backend, arena, widgets)` — copy up to 64 widgets, zero grid and
  state, set `cols=100`, `rows=40`, save the backend/arena. No allocation.
  Invalid `Widget.flags` bits panic unconditionally with
  `@panic("std_ui: widget flags invalid")` (same validation as `uiAdd`).
- `uiAdd(ui, widget) bool` — append one widget; `false` at the 64-widget cap or
  when `flags` uses a bit outside `1|2|4|8|16`.
- `uiLayout(ui)` — one-pass dock solver in declaration order: top, bottom, left,
  right, fill. `want_w`/`want_h` clamp to the remaining area. Hidden widgets
  take no space. A `panel` below the 20×3 pane minimum consumes no layout space
  but keeps a non-consuming one-row muted `pane too small` stub at its dock
  edge.
- `uiHitTest(ui, x, y) ?u16` — first declaration-order widget whose rect
  contains the cell; hidden and zero-rect widgets are excluded, as are panel
  rects with `h < 3` (the pane stub is not hit-testable).
- `uiHandle(ui, ev) bool` — route one event (see **Input**).
- `uiSetScroll(ui, x, y, w, h, dy)` — queue a vertical scroll for the next
  `uiDraw`; positive `dy` moves content down. `uiDraw` consumes and clears it.
- `uiDraw(ui, now_ms) bool` — consume a pending scroll, shift both ghosts when
  `UiBackend.scroll` succeeds, paint the new frame into `back`, emit changed
  runs, skip `begin`/`end` on an empty diff, then copy `back` to `front`.
  When `dirty_all` is set (theme/resize), the pending scroll is consumed
  without calling the backend: the frame is one full redraw, never a backend
  scroll plus a full redraw. Returns whether anything was emitted. Steady state
  never clears.
- `uiSurfaceView(ui, out)` — bind `out: *std_cell.Surface` to the current
  `cols`×`rows` slice of `ui.front`/`ui.back` (semantic-token cells). The view
  carries `dirty_all` as `force_all`, zero generation, and cleared forced rects;
  it aliases the `Ui` buffers without allocating or adding fields.
- `uiDrawShared(ui, now_ms, sink) bool` — shared retained-surface draw path for
  `std_present.CellSink`. Consumes one queued scroll first: when `dirty_all` is
  clear and scroll geometry is valid, `sink.scroll_fn(ctx, surface, x, y, w, h,
  dy)` owns the single array/backend shift or invalidation (`std_ui` performs no
  own shift). Paints the new frame into `back`, keeps exposed scroll rows on the
  legacy `ch=0` blank convention, calls `sink.present_fn(ctx, surface)` with the
  semantic-token view (the adapter converts to its palette shadow), commits
  `back` to `front`, and clears `dirty_all`/sets `drawn`. Returns the
  `present_fn` result. Dumps and token output continue to read the same
  semantic front buffers.
- `uiDumpCells(ui, out)` / `uiDumpTokens(ui, out)` — headless cell and token
  dumps over the semantic front grid. `uiDumpTree(ui, out)` — one line per
  widget.
- `uiReplay(ui, events)` — call `uiHandle` for each event in order; equivalent
  to direct calls.
- `uiResetDirty(ui)` — clear `dirty_all`.
- `uiThemeChanged(ui)` — mark every cell dirty (`dirty_all`).
- `uiSetAttention(ui, id, on)` — mark one widget id as the inline attention row
  (`attention` fg on `surface` bg for labels); `ui_app.attentionSet/Clear` wrap it.
- `tableCycleSort(model, col)` — cycle a table column `none → asc → desc → none`
  (`sort_dir` 0/1/2; `sort_col` `-1` when none).
- `pagerRestore(model)` — total/no-error in-place view restore from the
  app-owned `offset`: clamps past end, skips synthetic/pagebreak lines, sets
  `top_line` in scroll mode or `page_index`/page-start `top_line` in page mode;
  empty lines or pages reset to zeros and `selected_run = 0xFFFFFFFF`.
- `uiResize(ui, cols, rows)` — clamp to 80×25/100×40, store, mark dirty.
- `uiSelectAll(ui)` / `uiCopySelection(ui)` / `uiCutSelection(ui)` /
  `uiPasteClipboard(ui)` — selection clipboard for the focused edit/textarea.
  They exchange UTF-8 bytes through `UiBackend.clip_set`/`clip_get`; the
  app-common adapter folds to CP1252. Ctrl+A/C/X/V route here from `uiHandle`.
  Copy covers a full 1024-byte edit (the largest current cap); a larger
  selection fails closed, so copy returns false and cut leaves the text intact.

### Theme and colour

`std_ui` stores semantic tokens only; the app-common `examples/z98/common/ui_gfx.zig`
adapter maps them to the active `std_gfx` 16-entry palette.

- **Default theme is solarized**, selected before the first draw. White remains
  optional. `dark` is a live palette but not a persistence value.
- **Solarized/dark keep the semantic order** (token *n* → palette *n*).
- **White remaps only `panel`** (palette 1 is navy there) onto the light `field`
  fill entry, so normal `text` stays legible on `panel`, `surface`, `field`, and
  `alt`. All other tokens stay identity.
- **Unknown tokens are rejected** (no silent `idx & 15`). `bright` (15) stays
  range-valid but is reserved and never emitted by app chrome.
- **Theme switch:** call `ui_gfx.setTheme` (or `applyTheme`) and check success;
  a successful change forces a full token-grid repaint (`uiThemeChanged`) so a
  palette-only switch never relies on the cell dirty diff.

Theme and grid persistence is the app-common `examples/z98/common/ui_settings.zig`
helper:

```zig
pub const Settings = struct { theme: gfx.Theme, cols: u16, rows: u16 };
pub fn load(path: []const u8, out: *Settings) bool;
pub fn save(path: []const u8, s: *const Settings) bool;
```

It stores the fixed body `theme=solarized|white\ncols=<u16>\nrows=<u16>\n`
through `std_state` (CRC + `.tp`/`.bk` rollback) and caps the body at 512 bytes.
`load` starts from the defaults (**solarized, 100×40**) and only commits a fully
valid body; missing, corrupt, or out-of-format files return `false` with the
defaults intact. Persist only after a successful theme/resize change, not on
every keypress.

### Widgets

`WidgetKind` is `panel=0, label=1, button=2, edit=3, list=4, textarea=5,
scrollbar=6, tabs=7, splitter=8, progress=9, table=10, tree=11, pager=12`.
`Widget` gains no fields; the new kinds interpret `Widget.app` as a model
pointer cast with `@ptrCast` (`items` remains for list/textarea and is unused
by the new kinds). The model's leading `kind:u8` must equal the widget kind's
ordinal; a bind-time mismatch panics unconditionally in both `-fsafe` and
`-ffast` with `@panic("std_ui: widget/model kind mismatch")`.
`Widget.flags` bits are `1` focusable, `2` read-only, `4` hidden,
`8` default command target, `16` disabled. All other bits must be zero:
`uiAdd` returns `false`, and `uiInit` panics with
`@panic("std_ui: widget flags invalid")`.

The renderer paints absolute positions into `back` after any scroll ghost
shift, so a frame that differs from a pure shift is never shifted twice.

- **panel** fills its rect with the `panel` token. When it has at least 3×3
  cells, it paints a **one-cell frame** (`panel` fg on `surface` bg) around the
  rect and a **one-cell gutter** (`surface` fg on `panel` bg) on the edge facing
  the remaining layout area; both are distinct from the body (`text` on
  `panel`) so the chrome is visible in the token grid. On the first frame and
  `dirty_all` frames only, matching thin `UiBackend.rect` strips are emitted
  **after** the cell pass so they repeat rather than erase the chrome cells.
  Incremental frames repaint the cell chrome through the normal diff; a steady
  frame emits nothing.
- **label** draws folded text.
- **button** uses the state table below and centers its text.
- **edit** reads `edit_buf`/`edit_cap`, with the UI owning the gap, cursor, and
  selection. The gap is `[gap_start, gap_end)`; logical text is the prefix
  before the gap followed by the suffix from `gap_end`. The viewport scrolls
  horizontally (`scroll_x`) to keep the block caret visible; Home returns to
  column 0.
- **textarea** is the same buffer model rendered line by line, scrolling by
  `scroll_y`.
- **list** calls `ItemSource.render` per visible row; `sel_index` selects a row,
  `top_index` is the first visible row (`scroll_y` mirrors it). Keyboard
  selection follows the selected row, moving `top_index` only at the window
  edges; wheel scroll clamps to `count - view`.
- **scrollbar** draws a proportional `select` thumb: length is
  `view*view/count` (at least one cell, full track when content fits) and
  position derives from `top_index`. Dragging maps the pointer cell back to a
  content top and keeps `scroll_y == top_index`.
- **tabs** splits `Widget.text` on `|`; `sel_index` is the active tab
  (`accent2`).
- **splitter** draws a one-cell `|` or `-` line and accumulates the drag delta
  along its axis in `WidgetState.drag_accum`.
- **progress** renders `ProgressModel { kind:u8, mode:u8, label:[]const u8,
  value:u64, total:u64, rate_bps:u32, cancel_fn:fn(*void)void, ctx:*void }`.
  Row 0 shows the label left and a right-aligned 4-column percentage
  (`  0%`..`100%`, or `  --` when indeterminate); row 1 is a `#`/`-` bar (or
  `~` accent2/alt when indeterminate) and row 2 is the value/total, raw
  `rate_bps` and `[Esc] cancel` hint. `mode` 0 = determinate, 1 = indeterminate;
  `total == 0` is also indeterminate and `value > total` clamps to `total`.
  Focused Esc/Delete invokes `cancel_fn(ctx)`.
- **table** renders `TableModel { kind:u8, sort_dir:u8, col_count:u8,
  source:ItemSource, widths:[8]u16, aligns:[8]u8, sort_col:i16, selected:u32,
  top_row:u32, headers:[8][]const u8 }`. Row 0 is a fixed (non-scrolling)
  header using `widths`/`aligns` (0 left, 1 center, 2 right) with `...`
  truncation; a sorted column reserves its last cell for `^` (asc, `sort_dir=1`)
  or `v` (desc, `sort_dir=2`). `sort_col = -1` and `sort_dir = 0` mean none.
  Data rows come from `source.render` and use **source-owned layout**: the
  callback receives the widget-width `Cell` row buffer and must place each
  column's cells inside that column's `widths` segment, applying its `aligns`
  and `...` truncation (long cells must be truncated the same way as headers,
  with no bleed into the next column). The UI copies the returned row cells
  clipped to the widget width and overlays selected/disabled tokens; it does not
  re-column or re-truncate flat source cells because `ItemSource` has no
  per-column accessor. `selected`/`top_row` are clamped on paint/input,
  Up/Down/Home/End/PgUp/PgDn navigate, and header clicks cycle sorting.
  Sorting itself is the app's job; sort modes use the model constants
  (`TABLE_SORT_NONE/ASC/DESC`).
- **tree** renders `TreeModel { kind:u8, err:bool, source:TreeSource,
  selected:u32, top_row:u32 }` where `TreeSource { ctx, row_count_fn,
  render_row_fn, depth_fn, has_children_fn, expanded_fn, toggle_fn }` is
  embedded by value. Indent is 2 spaces per depth; child rows show `[-]`
  expanded or `[+]` collapsed, leaf rows `  "` (two spaces + quote), followed by
  one space and the callback label. Expanded state is callback-owned; Left
  collapses, Right expands, Enter toggles, and a double click toggles. Selected
  row is inverted and clamped; a `render_row_fn` error renders row `?` in
  `attention`/`panel` and sets `model.err=true` (cleared on a later successful
  paint).
- **pager** renders `PagerModel { kind:u8, mode:u8, rows:u16, measure:u16,
  doc:*const std_flow.Doc, lines:[]const std_flow.Line,
  pages:[]const std_flow.PageRange, offset:u32, top_line:u32, page_index:u32,
  selected_run:u32 }`. UI owns `rows` (set from widget height), `top_line`,
  `page_index`, `selected_run`; app owns `doc/lines/pages/offset/measure/mode`.
  `mode` 0 scroll, 1 page; `selected_run = 0xFFFFFFFF` is none (global run index
  across lines). Style tokens: h1 `select`, h2 `accent3`, h3 `accent4`, h4-h6
  `text`; strong `attention`, emph `accent3`, code `text` on `alt`, link `link`;
  quote normal `muted`; selected run inverts to `surface`/`select`. PgUp/PgDn,
  Up/Down, Left/Right (page), Home/End and wheel navigate; page turns use
  `PageRange` boundaries and never re-layout; synthetic separators consume one
  row and pagebreak lines consume none. The UI never mutates app-owned `offset`;
  call `pagerRestore` after repagination/offset changes.
- Hidden widgets are excluded from layout, hit-testing, focus, and painting.
  Disabled widgets draw `muted` on `panel` and are neither focusable nor
  clickable.

Widget state token pairs:

| State | fg | bg |
|---|---|---|
| normal | text | panel |
| hover | text | alt |
| focus | surface | select |
| selected | surface | select |
| pressed | surface | accent2 |
| disabled | muted | panel |
| error | attention | surface |

## Input

`UiEvent.now_ms` is an app-supplied monotonic millisecond clock.

- **Tab / Shift-Tab** move the focus ring in declaration order, skipping hidden
  and disabled widgets. With a modal open the ring is trapped in the top modal.
- **mouse-down** sets focus to the hit focusable widget and starts a drag
  capture. A second down on the same cell and button within 400 ms is
  synthesized as `clicks = 2`.
- **wheel** goes to the widget under the cursor, 3 lines per notch; lists and
  scrollbars clamp to `count - view`.
- **drag** is capture-tolerant: it ends on mouse-up, on mouse-down elsewhere,
  or after 2 s without movement. Scrollbar drags map the pointer cell to a
  content top; splitter drags accumulate the axis delta. Drag state and
  scrollbar-thumb updates for widgets outside the top modal are gated by
  `pointerAllowed`, so a background drag cannot move while a modal is open.
- **caret** is a block shown only within 3 s of activity and hidden on focus
  loss. `uiDraw(ui, now_ms)` drives the window; a `timer` event does not refresh
  activity.
- **modal stack** depth is 2. Enter invokes the default-target widget (flag 8)
  in the top modal; Esc cancels and pops it. Rendering dims cells outside the
  modal subtree to `muted`. Trust-decision payload (host, fingerprint,
  first-seen, not-after) stays app state; `std_ui` owns only the trap, default
  target, cancel, and dim contract.
- **clipboard** Ctrl+A selects all, Ctrl+C copies, Ctrl+X cuts, and Ctrl+V
  pastes for the focused edit/textarea. Ctrl+letters arrive as `.key` with the
  VK code in `code` and `ch == 0`; the same operations are exposed as
  `uiSelectAll`/`uiCopySelection`/`uiCutSelection`/`uiPasteClipboard`.
- **mods** bits are `1` shift, `2` ctrl, `4` alt, `8` meta; all other bits are
  ignored. Printable text arrives on `.char`; `.key` uses `KEY_*` codes
  (`KEY_BACKSPACE`, `KEY_TAB`, `KEY_ENTER`, `KEY_ESC`, `KEY_DELETE`,
  `KEY_LEFT`, `KEY_RIGHT`, `KEY_UP`, `KEY_DOWN`, `KEY_HOME`, `KEY_END`).
  Shared extended keys live in `sf/src/std_ui_keys.zig` (Win32 VK values):
  `KEY_PGUP=0x21`, `KEY_PGDN=0x22`, `KEY_INSERT=0x2D`, `KEY_F1=0x70` through
  `KEY_F10=0x79`; `mapRawVk` is the single raw-VK mapping used by
  `examples/z98/common/ui_replay.zig`'s `normalizeEventCode`/`mapGfxEvent`.
  `ui_gfx.zig` performs no key filtering/remapping and is unchanged.

### Cross-app `ui_app` helpers

`examples/z98/common/ui_app.zig` is target-neutral (imports only `std_ui` and
`std_ui_keys`) and centralizes the P5M5UI §6 conventions:

- `HelpState` + `helpConfigure/helpOpen/helpClose/helpModalClose/handleF1` —
  F1 key-map modal pushed onto the `std_ui` modal stack (focus trapped), closed
  by F1/Esc/Enter, restoring the previous focus. `helpModalClose` is the
  `EscStack` modal closer that also clears `HelpState.open`.
- `handleCtrlT(ui, ev, ctx, cycle_fn)` — recognizes Ctrl+T, calls the theme
  cycle callback, and marks all cells dirty via `std_ui.uiThemeChanged`.
- `EscStack` + `escConfigure/escPush/escSetModalCloser/escHandle` — Esc
  hierarchy (e.g. pager → list → library). Register `helpModalClose` or
  `confirmModalClose` after opening a modal; modal Esc then closes through the
  registered closer so `HelpState.open`/`ConfirmState.open`, modal stack, and
  saved focus stay synchronized. Without a registered closer it falls back to
  `std_ui.uiHandle` modal pop; after modal close, focus returns one hierarchy
  level per Esc.
- `attentionSet/attentionClear` — inline attention row text + token styling.
- `ConfirmState` + `confirmConfigure/confirmOpen/confirmCancel/confirmAccept` +
  `confirmModalClose` — destructive modal with numeric count and
  `"This action is irreversible."` warning, default focus on cancel, and a
  single action callback on accept; `confirmModalClose` synchronizes
  `ConfirmState.open` on Esc routed through `EscStack`.
- `wireProgressCancel/progressCancelKey/progressCancelIf` — progress cancel
  callback wiring and Esc/Delete key filter.

## Text fidelity

Display folding is per codepoint, one codepoint to one cell:

- ASCII 32–126 map to themselves;
- combining marks are dropped;
- any other codepoint (or malformed UTF-8) becomes `?` and increments the
  session `Ui.unmapped` counter.

There is no CP437 mapping. Storage, clipboard, URL, and wire formats keep the
original UTF-8 bytes; clipping is not storage.

## Notes and limits

- The backend is synchronous; `metrics`, `rect`, `draw`, `scroll`, `begin`,
  `end`, `clip_set`, `clip_get`, and `title` are plain function fields.
- Scroll-before-draw calls `UiBackend.scroll` once per delta on the legacy path.
  On success `std_cell.surfaceScroll` shifts both `front` and `back` ghosts
  once before the renderer paints, then std_ui restores the exposed band to
  `ch=0` blanks; on failure nothing shifts and the requested rectangle is
  force-diffed. `uiDrawShared` delegates both the backend shift and the single
  surface shift (or invalidation) to `CellSink.scroll_fn` and never shifts the
  arrays itself.
- Panel chrome is cell-first: the frame/gutter tokens live in the front grid.
  The thin `UiBackend.rect` strips are a full-redraw adapter hint emitted after
  the cell pass, never a substitute for the cells (a full-rect fill before the
  cells would be erased by the opaque cell paint).
- `Ui` is large (two 4000-cell grids); place it in static storage when stack
  headroom is tight.
- Token-grid fixtures for the four new widgets live in
  `repro/mi_matrix/stdlib_ui_{progress,table,tree,pager}_xmod/`; each is
  locally authored and prints `row NN | <text> | fg=<token> bg=<token>` rows
from `std_ui`'s own `Cell` front buffer. Existing `stdlib_ui_xmod` and
`stdlib_ui_qr_order_xmod` fixtures remain byte-identical;
`stdlib_ui_flags_panic_xmod` is the locally authored expected-failure probe for
`uiInit` invalid-flags panic (`@panic("std_ui: widget flags invalid")`, rc 133,
empty stdout).
