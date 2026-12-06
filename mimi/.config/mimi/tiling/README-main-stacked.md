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
│ Pass.new: unpack, read-only after    │
│   read the input       @was, @kind,  │
│                        @focused, ... │
│   areas                @full, @box   │
└───────────────────┬──────────────────┘
                    v
┌──────────────────────────────────────┐
│ Pass#call: build @next               │
│   reconcile            @next         │
│   command handlers     @next, focus  │
│   change_ratio         @next.ratio   │
│   drag                 @next, target │
│   resize               @next.ratio   │
│   focus_after_close    focus         │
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
the layout ignores. Nothing it sets changes later in the pass.

| Input | Becomes | Notes |
|---|---|---|
| `event.kind` | `@kind` | `window_closed`, `window_focus`, `window_move`, `window_resize`, `command`, and others that just relay out. |
| `event.name`, `event.args` | `@command`, `@args` | Only for `command` events. |
| `event.name` and `focused` | `@focused_command` | The command, only when a window here has focus. A floating window takes only `togglefloat`. The commands that act on the focused window read this. |
| `event.windows`, `event.modifiers` | read by `drag`, `resize` | The dragged windows and the keys held. |
| `windows` | `@by_id` | Each has `number` (the window ID), `frame`, `order` (0 is frontmost) and maybe `minSize`, the smallest size the window has accepted. |
| `focused` | `@focused` | An index into `windows`, turned into a window ID. Nil when focus isn't on a tiled window on this display. |
| `replaced` | `@selected_tab_changes` | `[{was, window}]`. A native tab is a window of its own, so when a tab group's selected tab changes, a new window ID takes the old one's frame. mimi reports any new window of the same app at a gone window's frame this way. `selected_tab_id` follows these. |
| `state` | `@was` | Last pass's output state as a frozen `State`, or empty the first time. Each window ID is followed to its tab group's selected tab through `selected_tab_id`. mimi's own `unmanaged` input is ignored: it only echoes the last output. |
| `display.visible`, `display.index`, `gap` | `@full`, `@box`, `@gap` | See below. |

**`areas`** works out where windows go. The **full area** is `display.visible`
minus the reserved space at each edge. The **box** is the full area minus the
gap at each edge.

## The steps in `call`

From `reconcile` on, the pass builds one thing: `@next`, a `State` that
becomes the output's state. Each step changes `@next` and nothing else. Focus
and a drag's target are return values passed to `finish`. Each method checks
that it can act, for example that the focused window is on the side.

1. **`reconcile`** starts `@next` from `@was`. Closed windows drop out, and
   floating windows stay out of main and the side. `togglefloat` adds or
   removes the focused window from the floating list here, since it changes
   which windows tile. If main ends up empty, it takes the first side window,
   else the focused window, else the first window. Windows in neither list are
   new and go to the bottom of the side. The maximized window stays maximized
   unless it closed, was floated, or focus moved to another window.
2. **Commands on the focused window.** A `case` on `@focused_command` runs
   `stack`, `unstack`, `swap` or `move` on the focused window, or
   `toggle_max`. It answers `stack_next` and `stack_prev` with `stack_step`,
   which picks the window to focus instead. No command both moves windows and
   changes focus. Commands are ignored while a floating window has focus,
   except `togglefloat`.
3. **`change_ratio`** handles `ratio`, which doesn't need focus. It widens or
   narrows main by the amount given, or returns to the base ratio on `reset`.
   With no side windows it does nothing.
4. **`drag`** handles side windows dragged with the mouse (`window_move`). It
   compares each window's center against last pass's line between the columns,
   and reuses `stack` and `swap`:

   | Center landed | Result | `target.action` |
   |---|---|---|
   | In main | joins main's stack | `stack` |
   | In main, shift held | trades places with the window shown in main | `swap` |
   | On the side | moves to the side slot it landed in | `insert` |

   It returns the last drag's target. mimi reads `target` only while the mouse
   button is down, to highlight the window the drag will act on.
5. **`resize`** handles a dragged column edge (`window_resize`): the ratio
   comes from the resized window's width, a side window's first. Drags and
   resizes are skipped while a window is maximized, because the frames then
   don't match the layout.
6. **`focus_after_close`** runs when no command picked focus. It checks
   whether the window that had focus last pass is gone, and picks the neighbor
   the file's header describes. Nil leaves focus alone. Clicks and other focus
   changes never reach it: mimi reports them as a `window_focus` pass, which
   only updates `state.focused`.

## Writing the output

7. **`finish`** settles `@next`, then only reads it. `clamp_ratio` keeps
   either column from getting narrower than `MIN_WIDTH` or than its widest
   window's `minSize`. If both can't fit, the ratio goes halfway between the
   limits. With no side windows the ratio is left alone. `@next.focused`
   records the new focus, or the current one. Then it places the windows:

   | Arrangement | Main | Side |
   |---|---|---|
   | One window | the full area, without the gap | |
   | Only main, stacked | the box | |
   | Both | the box's left `inner × ratio` points | the rest, after a gap |

   `inner` is the box's width minus one gap. Side windows share the height
   equally; a window whose minimum height is larger overlaps the one below it.
   The maximized window then goes over the full area.
8. **`output`** builds the object, rounding frames to whole points:

| Output | From | Notes |
|---|---|---|
| `frames` | `@next.main`, `@next.side` | `[{number, frame}]`. Main's windows share one frame and come first, then the side top to bottom. |
| `state` | `@next` | `main`, `side`, `floating`, `ratio`, `focused`, `maximized`. |
| `focus` | steps 2 and 6 | Left out when focus shouldn't change. |
| `stacks` | `@next.main` | `[{windows, active}]` when main holds two or more windows. `active` is the window shown. |
| `target` | step 4 | Left out when no drag acted. |
| `unmanaged` | `@next.floating` | Left out when empty. mimi stops watching these windows, so dragging one doesn't relayout or show a drop zone. |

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

`stack` moves 102 into main, and 103 fills the side:

```json
{"frames":[{"number":101,"frame":{"x":10,"y":50,"width":885,"height":1109}},
           {"number":102,"frame":{"x":10,"y":50,"width":885,"height":1109}},
           {"number":103,"frame":{"x":905,"y":50,"width":885,"height":1109}}],
 "state":{"main":[101,102],"side":[103],"floating":[],"ratio":0.5,"focused":102,"maximized":null},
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