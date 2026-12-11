# stdlib_ui_xmod — std_ui Task 1 contracts

## What it tests

The first `std_ui` contract surface from the P5-M4D design §6.1, before layout,
draw, scroll, widgets, or input exist:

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

## Contract

stdout is byte-exact and deterministic; `expected.rc` is 0. All checks are
`@panic`-guarded, so any drift aborts instead of printing a wrong golden.

GREEN stdout:

```
ui cell=4 ws=68 tokens=16 flags=31 copy=64 full=0 dump=7
```

`ws` is the observed `@sizeOf(WidgetState)`; the design caps it at 72. The
fixture uses the exact field order from design §6.1.

## Harness

Pinned in `scripts/stdlib/expected_dirs.txt` and run by
`run_fixtures.sh` (`-ffast`). This stdlib fixture also runs under `-fsafe`
because the project has no separate safe harness for it.
