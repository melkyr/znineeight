> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_ui_xmod — std_ui contract fixture (Tasks 1-8)

## What it tests

The `std_ui` contract surface from the P5-M4D design §6.1 and the post-M4D UI
repair (Task 8), before app-specific wiring:

- `@sizeOf(Cell) == 4`, `@sizeOf(WidgetState) <= 72`, one-byte `ThemeToken`.
- The 16-token table (`surface`=0 … `attention`=14, reserved `bright`=15) in order.
- `WidgetKind` 0..8, `Dock` 0..4, `UiEventKind` 0..11.
- A `UiBackend` literal with all nine plain-`fn` callbacks plus `ctx`; every
  callback is invoked through its stub.
- `widgets: []const Widget` copying in `uiInit`: 3 copies, then the 64 cap.
- `uiAdd` returns `false` on the 65th widget and rejects unknown
  `Widget.flags` bits (`>31`); bits 1/2/4/8/16/31 are accepted.
- `uiInit` sets `cols=100`, `rows=40` and zeroes states, front, back,
  `widget_count`, `focus`, scroll fields, `now_ms`, `last_activity_ms`,
  `modal_count`, `modals`, and `dirty_all` with no allocation.
- `uiResetDirty` clears `dirty_all`.
- `uiDumpCells` emits the front grid row-major, trims trailing row spaces, and
  writes `\n` after each row.
- Layout: dock solver, pane minimum/stub, hit-testing, tree and token dumps,
  resize clamp.
- Draw: dirty diff, empty-frame skip, theme/resize invalidation, backend scroll
  with exposed-band emission and failed-scroll full-diff fallback.
- Widgets/input: edit gap buffer, focus ring, modal stack, wheel, double-click,
  drag expiry, caret window, replay.

Task 8 additions (line `ui6`):

- **Frames/gutters:** panels >=3×3 paint a one-cell frame (`panel` fg on
  `surface` bg) into `front` around the rect and a one-cell gutter (`surface`
  fg on `panel` bg) on the edge facing the remaining layout area; the assertions
  read those front cells directly. On the first/`dirty_all` frame, matching thin
  `UiBackend.rect` strips are recorded after the cell pass. A steady-state frame
  emits no chrome, `begin`, or draw runs, and an incremental content frame emits
  draws but no `rect`.
- **Proportional scrollbar:** thumb length/position derive from
  `items.count` vs the viewport and the authoritative `top_index`; content that
  fits fills the whole track. Dragging the track from the top to a mid row maps
  the pointer cell back to a content top and keeps `scroll_y == top_index`.
- **Selected-row follow:** Up/Down keep the selected row visible by moving
  `top_index` only at the window edges; wheel scroll clamps to `count - view`.
- **Horizontal caret:** an edit whose caret leaves the viewport scrolls
  `scroll_x` so the block caret stays visible; Home returns to column 0.
- **Splitter drag:** vertical/horizontal splitters accumulate the pointer delta
  along their axis in `drag_accum` (drag capture still ends on up/elsewhere/2 s).
- **Modal:** Enter invokes the top modal's default target, Esc pops it, and
  background cells dim to `muted`; modal cells are not dimmed.
- **Clipboard:** Ctrl+A/C/X/V (and `uiSelectAll`/`uiCopySelection`/
  `uiCutSelection`/`uiPasteClipboard`) exchange the selected UTF-8 bytes through
  `clip_set`/`clip_get`; cut deletes the selection and paste replaces it. Copy
  covers a full 1024-byte edit (the largest current cap); an oversize selection
  fails closed, so copy returns false and cut leaves the text intact.

## Contract

stdout is byte-exact and deterministic; `expected.rc` is 0. All checks are
`@panic`-guarded, so any drift aborts instead of printing a wrong golden.

GREEN stdout:

```
ui cell=4 ws=68 tokens=16 flags=31 copy=64 full=0 dump=7
ui2 layout=3 hit=2 tree=135 tok=6 resize=80x25 stub=2
ui3 skip=0 one=1 theme=4000 resize=2000 scroll=1 exposed=4 fail=16 reset=0 shift=1
ui4 edit=2 modal=0 wheel=2 dbl=2 drag=3 caret=3 mods=3 replay=1 shift=1
ui4fix sel=3 type=4 modal=3 wheel=5 unmap=1
ui5 stub=1 ta=1 sb=1 tabs=1 list=1 states=3 dscroll=4000 mdrag=0
ui6 frames=14 steady=0 sb=4 tail=2 small=1 list=7 caret=6 clip=4 split=3 modal=1
```

`ws` is the observed `@sizeOf(WidgetState)`; the design caps it at 72. The
fixture uses the exact field order from design §6.1. `ui6 frames` counts the
thin frame/gutter `rect` strips on the first frame (top panel 5 + left panel 5 +
fill panel 4 = 14); the frame/gutter tokens themselves are asserted on `front`.

## Harness

Pinned in `scripts/stdlib/expected_dirs.txt` and run by
`run_fixtures.sh` (`-ffast`). This stdlib fixture also runs under `-fsafe`
because the project has no separate safe harness for it.
