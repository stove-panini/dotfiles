# main-stacked

A mimi tiling layout: a **main** area on the left and a column of **side**
windows on the right. Main can hold several windows in one frame, shown one at
a time. The exact commands and mouse actions are listed at the top of
`main-stacked.rb`; the code's comments cover the details.

```
┌────────────────────────┬───────────────┐
│                        │    side 1     │
│   main (a stack:       ├───────────────┤
│   one window shown,    │    side 2     │
│   the rest behind it)  ├───────────────┤
│                        │    side 3     │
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

- **Main and side.** New windows join the bottom of the side, and side windows
  share its height evenly. A lone window fills the display without the gap.
- **Stacking.** `stack` moves the focused side window into main, `unstack`
  moves it back, and `stack_next` and `stack_prev` flip through main's stack.
  Main always keeps at least one window.
- **Rearranging.** `swap` trades the focused side window with the one shown in
  main. `move up` and `move down` reorder the side.
- **Ratio.** `ratio +0.05` and `ratio -0.05` widen or narrow main, and `ratio
  reset` returns to the starting ratio. No column gets narrower than 500
  points, or than the widest minimum an app in it has refused to go below.
- **Mouse** (with `tiling.relayout_on_drag`). Drag the edge between the
  columns to set the ratio. Drag a side window to main to stack it, or
  shift-drag it to swap it in. Drag it within the side to reorder.
- **Maximize.** `togglemax` fills the display with the focused window until
  you run it again or focus another window.
- **Float.** `togglefloat` leaves the focused window untiled where it is, or
  tiles it again at the bottom of the side.
- **Focus after closing.** When the focused window closes, focus goes to its
  neighbor: the side window below it or above, or the next window in main's
  stack.

## The pipeline

mimi writes one JSON line to the layout's stdin per display whenever
something happens: a window opens, closes, gets focus or is dragged, or a
command runs. For each, the layout writes back one line with a frame for every
window. `Runner` handles the lines; a `Pass` turns one input into one output:

```
                  input JSON
                       │
                       v
┌─ Pass.new: read the input ───────────────────┐
│ event              @kind, @command, @args    │
│ windows, focused   @by_id, @focused          │
│ display, gap       @usable, @content, @gap   │
│ state              @was                      │
└──────────────────────┬───────────────────────┘
                       v
┌─ Pass#call: build @next ─────────────────────┐
│ reconcile          start from @was, drop     │
│                    closed windows, add new   │
│ handlers           commands, ratio, drags    │
│ focus_after_close  pick a neighbor to focus  │
└──────────────────────┬───────────────────────┘
                       v
┌─ finish: derive the output from @next ───────┐
│ frames, stacks, floats, focus, drag target   │
│ state: @next itself                          │
└──────────────────────┬───────────────────────┘
                       v
                  output JSON
```

The layout keeps nothing in memory between passes, even in resident mode. What
it must remember goes into the output's `state`, which mimi hands back as the
next pass's `@was`.

Windows go in two nested areas. The **usable area** (`@usable`) is the
display's visible area minus any reserved edges; a lone or maximized window
fills it. The **content area** (`@content`) is the usable area minus the gap
at each edge; main and the side tile in it.
