# main-stacked

A mimi tiling layout: a **main** area on the left and a column of **side**
windows on the right. Main can hold several windows in one frame, shown one at
a time. The commands, mouse actions and focus rules are listed at the top of
`main-stacked.rb`. This file describes how one input becomes one output.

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
invisibly behind the one shown.

The arguments are `name=value` pairs, in any order:

| Argument | Default | Meaning |
|---|---|---|
| `ratio` | 0.5 | Main's share of the width. The layout starts from it and `ratio reset` returns to it. |
| `top`, `right`, `bottom`, `left` | 0 | Points reserved at that display edge for something other than tiled windows, such as a status bar or the sides of an ultrawide. |

To reserve space on one display only, give that display its own layout line:

```toml
[tiling]
layout = "~/.config/mimi/tiling/main-stacked.rb ratio=0.5 top=32"

[[tiling.layouts]]
display = 2
layout = "~/.config/mimi/tiling/main-stacked.rb ratio=0.5 top=32 left=600 right=600"
```

## The pass

mimi writes one JSON object per line to the layout's stdin, one per display,
whenever something happens: a window opens, closes, gets focus or is dragged,
or a command runs. For each, the layout writes one JSON object back on stdout
with a frame for every window. `Runner` handles the lines; a `Pass` turns one
input into one output:

```
               input JSON
                    │
                    v
┌──────────────────────────────────────┐
│ Pass.new                             │
│   read the input and state           │
│   toggle_float         @floating     │
│   areas                @full, @box   │
│   arrange              @main, @side  │
└───────────────────┬──────────────────┘
                    v
┌──────────────────────────────────────┐
│ Pass#call                            │
│   on_stack_step ||     focus         │
│     focus_after_close                │
│   on_stack             @main, @side  │
│   on_unstack           @main, @side  │
│   on_swap              @main, @side  │
│   on_move              @side         │
│   handle_drags         @main, @side, │
│                        drag_target   │
│   adjust_ratio         ratio         │
│   finish               output        │
└───────────────────┬──────────────────┘
                    v
               output JSON
```

The layout keeps nothing in memory between passes, even when mimi runs it in
resident mode. What it must remember goes into the output's `state`, and mimi
hands it back on the next pass for the same display and space.

## Reading the input

`initialize` reads every input field the layout uses. mimi sends more, which
the layout ignores.

| Input | Becomes | Notes |
|---|---|---|
| `event.kind` | `@kind` | `window_closed`, `window_focus`, `window_move`, `window_resize`, `command`, and others that just relay out. |
| `event.name`, `event.args` | `@command`, `@args` | Only for `command` events. |
| `event.name` and `focused` | `@focused_command` | The command, only when a window here has focus. The commands that act on the focused window read this. |
| `event.windows`, `event.modifiers` | read by `handle_drags`, `ratio_from_resize` | The dragged windows and the keys held. |
| `windows` | `@by_number` | Each has `number`, `frame`, `order` (0 is frontmost) and maybe `minSize`, the smallest size the window has accepted. |
| `focused` | `@focused` | An index into `windows`, turned into a window number. Nil when focus isn't on a tiled window on this display. |
| `replaced` | `@renames` | `[{was, window}]`, for windows that took another's place, such as a native tab brought to the front. `current_number` follows these. |
| `state` | `@state`, `@was_*` | Last pass's output state, or `null` the first time. Window numbers are followed through `@renames`. |
| `display.visible`, `display.index`, `gap` | `@full`, `@box`, `@gap` | See step 1. |
| `state.floating` | `@floating` | Floating windows still open here. `togglefloat` adds or removes the focused window. mimi's own `unmanaged` input is ignored: it only echoes the last output. |

Then it runs the first two steps.

1. **`areas`**: the **full area** is `display.visible` minus the reserved
   space at each edge.
   The **box** is the full area minus the gap at each edge.
2. **`arrange`** rebuilds `@main` and `@side` from the remembered lists, keeping
   only windows still open and not floating. If main ends up empty, it takes the first side
   window, else the focused window, else the first window. Windows in neither
   list are new and go to the bottom of the side.

## The steps in `call`

The steps change only `@main` and `@side`. Everything else they produce is a
return value passed to `finish`. `call` picks the steps that react to this
pass's event: one command step, or `handle_drags` for a `window_move`. The
focus, ratio and finish steps run on every pass, since a window can close,
appear or change size on any event. Each method still checks that it can act,
for example that the focused window is on the side.

3. **Focus.** `on_stack_step` answers `stack_next` and `stack_prev` by stepping
   through main's stack. Otherwise `focus_after_close` checks whether the
   window that had focus last pass is gone, and picks the neighbor the file's
   header describes. Either one gives the window for mimi to focus; nil leaves
   focus alone. Clicks and other focus changes never reach these: mimi reports
   them as a `window_focus` pass, which only updates `state.focused`.
4. **Commands on the focused window.** A `case` on `@focused_command` runs
   `on_stack`, `on_unstack`, `on_swap` or `on_move`.
   Focus was picked before them, so no command both moves windows and changes
   focus. The other commands act where their result is computed: `ratio` in
   `adjust_ratio`, `togglemax` in `maximize`, `togglefloat` in `initialize`
   since it changes which windows `arrange` sees. Other commands are ignored
   while a floating window has focus.
5. **`handle_drags`** handles side windows dragged with the mouse
   (`window_move`). It compares each window's center against last pass's line
   between the columns:

   | Center landed | Result | `target.action` |
   |---|---|---|
   | In main | joins main's stack | `stack` |
   | In main, shift held | trades places with the window shown in main | `swap` |
   | On the side | moves to the side slot it landed in | `insert` |

   It returns the last drag's target. mimi reads `target` only while the mouse
   button is down, to highlight the window the drag will act on. Drags and
   resizes are skipped while a window is maximized, because the frames then
   don't match the layout.
6. **`adjust_ratio`** starts from last pass's ratio, takes a new one from a
   resized window's width, then applies a `ratio` command. It clamps the
   result so neither column is narrower than `MIN_WIDTH` or than its widest
   window's `minSize`. If both can't fit, the ratio goes halfway between the
   limits. With no side windows the ratio is left alone.

## Writing the output

7. **`finish`** places the windows:

   | Arrangement | Main | Side |
   |---|---|---|
   | One window | the full area, without the gap | |
   | Only main, stacked | the box | |
   | Both | the box's left `inner × ratio` points | the rest, after a gap |

   `inner` is the box's width minus one gap. Side windows share the height
   equally; a window whose minimum height is larger overlaps the one below it.
   `maximize` then puts the `togglemax` window over the full area.
8. **`output`** builds the object, rounding frames to whole points:

| Output | From | Notes |
|---|---|---|
| `frames` | `@main`, `@side` | `[{number, frame}]`. Main's windows share one frame and come first, then the side top to bottom. |
| `state` | `@state` | `main`, `side`, `ratio`, `focused`, `maximized`, `floating`. |
| `focus` | step 3 | Left out when focus shouldn't change. |
| `stacks` | `@main` | `[{windows, active}]` when main holds two or more windows. `active` is the window shown. |
| `target` | step 5 | Left out when no drag acted. |
| `unmanaged` | `@floating` | Left out when empty. mimi stops watching these windows, so dragging one doesn't relayout or show a drop zone. |

When a display has no windows left, the output's state is `null`. The display
starts over, forgetting its ratio and stack order.

## Example

Window 101 is in main, 102 and 103 are on the side, and 102 has focus. The
user runs `mimi tiling cmd stack`:

```json
{"version":1,"event":{"kind":"command","name":"stack","args":[]},
 "display":{"index":1,"frame":{"x":0,"y":0,"width":1800,"height":1169},
            "visible":{"x":0,"y":40,"width":1800,"height":1129}},
 "space":2,"gap":10,"focused":1,
 "windows":[{"number":101,"frame":{"x":10,"y":50,"width":885,"height":1109},"order":1},
            {"number":102,"frame":{"x":905,"y":50,"width":885,"height":550},"order":0},
            {"number":103,"frame":{"x":905,"y":610,"width":885,"height":549},"order":2}],
 "state":{"main":[101],"side":[102,103],"ratio":0.5,"focused":102}}
```

`on_stack` moves 102 into main, and 103 fills the side:

```json
{"frames":[{"number":101,"frame":{"x":10,"y":50,"width":885,"height":1109}},
           {"number":102,"frame":{"x":10,"y":50,"width":885,"height":1109}},
           {"number":103,"frame":{"x":905,"y":50,"width":885,"height":1109}}],
 "state":{"main":[101,102],"side":[103],"ratio":0.5,"focused":102,"maximized":null,"floating":[]},
 "stacks":[{"windows":[101,102],"active":102}]}
```

The JSON is wrapped here for reading; on the wire each object is one line.

## From a terminal

Run with a terminal on stdin, `./main-stacked.rb ratio=0.6` lays out the real
desktop once. It takes the inputs from `mimi tiling preview --input`, with
`null` state, and sends every frame to `mimi action apply_frames`. To see the
frames without moving anything, use `mimi tiling preview`. To run one pass by
hand, pipe in one input line.

## Defaults in the code

| Setting | Constant | Default |
|---|---|---|
| Narrowest column | `Pass::MIN_WIDTH` | 500 points |