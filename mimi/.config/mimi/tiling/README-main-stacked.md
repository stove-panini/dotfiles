# main-stacked

A mimi tiling layout: a **main** area on the left and the **aux** column of
windows on the right. Main can hold several windows in one frame, shown one at
a time. Features lists every command and mouse action; the code's comments
cover the details.

```
┌────────────────────────┬───────────────┐
│                        │     aux 1     │
│   main (a stack:       ├───────────────┤
│   one window shown,    │     aux 2     │
│   the rest behind it)  ├───────────────┤
│                        │     aux 3     │
└────────────────────────┴───────────────┘
 <──── ratio × width ───>
```

## Setup

Needs Ruby 4.0 or later. In `~/.config/mimi/config.toml`:

```toml
[tiling]
layout = "~/.config/mimi/tiling/main-stacked.rb ratio=0.5"

[tiling.stackbar]
enabled = true
```

The stackbar is required: without it, the windows stacked in main sit
invisibly behind the one shown. Arguments are `name=value` pairs:

| Argument | Default | Meaning |
|---|---|---|
| `ratio` | 0.5 | Main's share of the width. `ratio reset` returns to it. |
| `top`, `right`, `bottom`, `left` | 0 | Points kept clear at a display edge, such as for a status bar. |

To reserve space on one display only, give it its own layout entry. This keeps
tiling centered on an ultrawide that is display 2:

```toml
[[tiling.layouts]]
display = 2
layout = "~/.config/mimi/tiling/main-stacked.rb ratio=0.5 left=600 right=600"
```

## Features

- **Main and aux.** New windows join the bottom of the aux column, and aux
  windows share its height evenly. A lone window fills the display without
  the gap.
- **Stacking.** `stack` moves the focused aux window into main, `unstack`
  moves it to the bottom of the aux column, and `stack_next` and `stack_prev`
  flip through main's stack. Main always keeps at least one window.
- **Rearranging.** `swap` trades the focused aux window with the main window,
  or the main window with the top aux window. Focus stays in the slot it was
  in, on the window that arrives there. `move up` and `move down` reorder the
  aux column.
- **Ratio.** `ratio +0.05` and `ratio -0.05` widen or narrow main, and `ratio
  reset` returns to the starting ratio. No column gets narrower than 500
  points, or than the widest minimum an app in it has refused to go below.
- **Mouse** (with `tiling.relayout_on_drag`). Drag the edge between the
  columns to set the ratio. Drag an aux window to main to stack it, or up
  or down to reorder. Drag a window in main's stack to aux to unstack it at
  that slot; main's last window stays.
- **Maximize.** `togglemax` fills the display with the focused window until
  you run it again or focus another window.
- **Float.** `togglefloat` leaves the focused window untiled where it is, or
  tiles it again at the bottom of the aux column.
- **Focus after closing.** When the focused window closes, focus goes to its
  neighbor: the aux window below it or above, or the next window in main's
  stack.

## The pipeline

mimi writes one JSON line to the layout's stdin per display whenever
something happens: a window opens, closes, gets focus or is dragged, or a
command runs. For each, the layout writes back one line with a frame for every
window. `Runner` handles the lines; `Input.from` reads one, and `Layout.run`
turns it into one output:

```
                  input JSON
                       │
                       v
┌─ Input.from: read the input, read-only ──────┐
│ event              kind, command, args       │
│ windows, focused   by_id, focused            │
│ display, gap       usable, content, gap      │
│ state              was: last pass's State    │
└──────────────────────┬───────────────────────┘
                       v
┌─ Layout.run: build out, an Output ───────────┐
│ reconcile          start from was, drop      │
│                    closed windows, add new   │
│ commands, events   commands, drags, resizes  │
│ focus_after_close  pick a neighbor to focus  │
└──────────────────────┬───────────────────────┘
                       v
┌─ finish: build the output hash from out ─────┐
│ frames, stacks, floats, focus, drag target   │
│ state: out's saved fields                    │
└──────────────────────┬───────────────────────┘
                       v
                  output JSON
```

The layout keeps nothing in memory between passes, even in resident mode. What
it must remember goes into the output's `state`, which mimi hands back as the
next pass's `input.was`.

Windows go in two nested areas. The **usable area** (`input.usable`) is the
display's visible area minus any reserved edges; a lone or maximized window
fills it. The **content area** (`input.content`) is the usable area minus the
gap at each edge; main and aux tile in it.
