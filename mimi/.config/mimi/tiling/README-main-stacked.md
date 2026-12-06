# main-stacked

A tiling layout for macOS: a large **main** area on the left and a column of
**side** windows on the right. Main can hold several windows in the same spot,
which mimi renders like a deck of cards with `[tiling.stackbar]`.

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

The layout is two files:

| File | What it holds |
|---|---|
| `main-stacked.rb` | The layout itself. |
| `tiling.rb` | Shared helpers any Ruby layout can use: frames, padding, maximize, the I/O loop. |

Both need Ruby 4.0 or later.

## How mimi runs it

The layout never touches windows itself. A window manager, **mimi**, does
that. mimi watches the desktop through the macOS Accessibility API, and when
something happens (a window opens, closes, gets focus, is dragged, or the user
runs a command) it asks the layout where every window should go. The layout
answers with rectangles, and mimi moves the windows there through the same
Accessibility API.

```
┌─────────────────────────┐
│ macOS Accessibility API │
└──────┬──────────────────┘
       │ window      ^ move and
       │ events      │ resize windows
       v             │
┌────────────────────┴────┐                     ┌─────────────────┐
│          mimi           ├─── input object ───>│ main-stacked.rb │
│                         │<─── output object ──┤                 │
└─────────────────────────┘                     └─────────────────┘
```

The layout is a plain filter on stdin and stdout:

- Each **input** is one JSON object describing one display: its windows,
  what just happened, and the state the layout returned last time.
- For each input, the layout prints exactly one **output** object: a frame
  for each window, plus new state.
- Each object is written on a single line, so a newline marks where one ends.

mimi runs the layout once per display, so a pass only ever sees one display's
windows. Even with `layout_mode = "resident"` in mimi's config, where one Ruby
process stays running and handles every pass, the layout keeps nothing in
memory between passes: anything it needs to remember goes into `state`, which
mimi stores and hands back on the next pass.

It's set up in `~/.config/mimi/config.toml`:

```toml
[tiling]
layout = "~/.config/mimi/tiling/main-stacked.rb 0.5"

[tiling.stackbar]
enabled = true
```

The optional argument is the starting **ratio**: main's share of the width
(0.5 if left out).

The stackbar is required. Stacked windows share main's frame, so without it
they sit invisibly behind the one shown and nothing marks that they're there.

## Terms

| Term | Meaning |
|---|---|
| **window number** | mimi's ID for a window. Every list in state is a list of these. |
| **frame** | A rectangle `{x, y, width, height}` in points, with the origin at the top-left of the main screen and y growing down. |
| **main** | The ordered list of windows in the left area. It always holds at least one. |
| **side** | The ordered list of windows in the right column, top to bottom. |
| **shown in main** | The window on top of main's stack: the one in main that has focus or is about to get it, else main's frontmost window. |
| **ratio** | Main's share of the width that main and the side split. |
| **gap** | Points between windows and at the edges of the display. mimi sends the value from its config. |
| **padding** | Extra points kept clear at a display edge, outside the gap. Set with the `padding` command. |

## Input

These are the fields the layout reads. mimi sends more, and the layout
ignores the rest.

| Field | Use |
|---|---|
| `event.kind` | What happened: `window_closed`, `window_focus`, `window_move`, `window_resize`, `command`, `preview`, and others. Any kind the layout doesn't name below still triggers a normal layout pass. |
| `event.name`, `event.args` | For `command`: the command's name and its arguments, as strings. |
| `event.windows` | For drags: the windows that were moved or resized. |
| `event.modifiers` | For drags: the modifier keys held, such as `"shift"`. |
| `display.index` | Which display this is, for per-display padding. |
| `display.visible` | The display's usable frame, without the menu bar and Dock. |
| `gap` | The gap in points. |
| `windows` | The tiled windows on this display, in mimi's order. Each has `number`, `frame`, `order` (0 is frontmost), and optionally `minSize`. |
| `windows[].minSize` | The smallest `{width, height}` mimi has seen this window accept. mimi learns it when a window refuses to shrink. A 0 on an axis means no known limit. |
| `focused` | The index into `windows` of the focused window, or -1 when focus is not on a tiled window on this display. |
| `state` | What this layout returned last pass on this display and space, or `null` the first time. |
| `replaced` | Windows that took another's place, as `[{was, window}]`. For example, when a native macOS tab is brought to the front, the new tab gets a new number. The layout swaps the old number for the new one everywhere in state. |
| `unmanaged` | Windows mimi's rules say not to tile. The layout passes this back unchanged. |

## Output

| Field | Meaning |
|---|---|
| `frames` | `[{number, frame}]` for every tiled window, rounded to whole points. Main's windows come first and all share one frame, then the side top to bottom. |
| `state` | What to hand back next pass (see [State](#state)). |
| `focus` | A window mimi should focus. Left out when focus shouldn't change. |
| `stacks` | `[{windows, active}]` describing main's stack, when it holds more than one window. |
| `target` | `{window, action}` naming the window a drop acted on and what happened: `swap`, `stack` or `insert`. |
| `unmanaged` | Passed back from the input. |

Any of `focus`, `stacks`, `target` and `unmanaged` is left out when it's
empty.

### Example

Three windows: 101 in main, 102 and 103 on the side, with 102 focused. The user
runs `mimi tiling cmd stack`:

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

102 moves into main on top of 101, and 103 now fills the side:

```json
{"frames":[{"number":101,"frame":{"x":10,"y":50,"width":885,"height":1109}},
           {"number":102,"frame":{"x":10,"y":50,"width":885,"height":1109}},
           {"number":103,"frame":{"x":905,"y":50,"width":885,"height":1109}}],
 "state":{"main":[101,102],"side":[103],"ratio":0.5,"focused":102,"maximized":null},
 "stacks":[{"windows":[101,102],"active":102}]}
```

(The JSON is wrapped here for reading. mimi and the layout write each object on a single line.)

## State

| Key | Meaning |
|---|---|
| `main` | Main's windows, in stack order. |
| `side` | The side's windows, top to bottom. |
| `ratio` | The current ratio. |
| `focused` | The window that had focus at the end of the pass, so the next pass can tell when it closed. |
| `maximized` | The window filling the display under `togglemax`, or `null`. |
| `padding` | Padding set by commands: any of `top`, `right`, `bottom`, `left` in points, and `off: true` to turn padding off. Missing until a `padding` command is used. |

When a display has no tiled windows left, the layout returns `null` state on
purpose. The display starts over: the ratio, padding and stack order are
forgotten.

## One pass, step by step

`MainStacked#call` runs these steps in order. Each step can change the
arrangement or set the window to focus, and later steps see those changes.

### 1. Work out the areas

- **Full area**: `display.visible`, shrunk by padding at each edge. A
  `padding` command in this pass is applied to state first.
- **Box**: the full area shrunk by the gap at each edge. Windows are tiled
  inside the box.

### 2. Rebuild main and the side

The saved lists are first renamed for any `replaced` windows. Then:

1. **main** = saved main, keeping only windows still open, in the same order.
2. If that left main empty, main gets the first saved side window that's
   still open. If there's none, main gets the focused window, or else the first
   window in mimi's order. On the very first pass (no state), this puts the
   focused window in main.
3. **side** = saved side, keeping only windows still open and not in main.
4. Any window in neither list is new. New windows go to the bottom of the side,
   in mimi's order.

### 3. Keep focus in place when the focused window closes

If the window saved as `focused` is no longer open, and either this event is
`window_closed` or focus is on this display, the layout picks a window to
focus. A window moved to another display takes focus with it, so focus is off
this display and the layout leaves focus alone.

| The closed window was | Focus goes to |
|---|---|
| On the side | The nearest side window below it. If there's none, the nearest above. If the side is now empty, the window shown in main. |
| In main | The next window in main's stack, wrapping around to the start. If main is now empty, the side window that was moved into main in step 2. |

### 4. Run a command

Users send commands with `mimi tiling cmd <name> [args]`, usually bound to
hotkeys. The commands in this table only run when focus is on a tiled window
on this display, and they act on that window.

| Command | Effect |
|---|---|
| `stack` | Move the focused side window into main, on top of main's stack. |
| `unstack` | Move the focused main window to the bottom of the side. Does nothing if it's main's only window. |
| `swap` | Trade places between the focused side window and the window shown in main. |
| `move up` / `move down` | Swap the focused side window with its neighbor above or below. Stops at the top and bottom; doesn't wrap. |
| `next` / `prev` | Focus the next or previous window in main's stack, wrapping around. It starts from the focused window if that's in main, else from the window shown in main. Does nothing when main has one window. |

These commands run in the step shown, whether or not a window here has focus:

| Command | Effect | Step |
|---|---|---|
| `ratio +0.05` / `ratio -0.05` | Add the amount to the ratio. | 6 |
| `ratio reset` | Go back to the ratio given on the command line. | 6 |
| `togglemax` | Fill the full area with the focused window (see [Maximize](#maximize)). | 7 |
| `padding <side> <points>` | Set padding on one edge (`top`, `right`, `bottom` or `left`). | 1 |
| `padding off` / `padding on` | Turn padding off for every edge, or back on. | 1 |
| `padding reset` | Forget every padding command. | 1 |

Any other command name is ignored.

### 5. Handle dropped windows

This step only runs when the event is `window_move`, the user drags windows
with the mouse, and mimi has `tiling.relayout_on_drag` turned on. It's skipped
when the side is empty, since there's no side window to drop. It's also skipped
when a window is maximized, because then the window positions don't reflect the
layout.

For each dropped window that's on the side, the layout looks at where the
window's center landed. The line between main and the side comes from the ratio
in state, before step 6 changes it.

| Center landed | Shift held | Result | `target.action` |
|---|---|---|---|
| Right of the line | — | The window moves to the side slot its center is in: each slot is a window's height plus the gap below it. A drop above the first slot or below the last lands in that slot. Dropping on its own slot does nothing. | `insert` |
| Left of the line | No | The window trades places with the window shown in main. | `swap` |
| Left of the line | Yes | The window joins main's stack. | `stack` |

Windows dragged out of main aren't handled. When the frames are applied, they
snap back.

### 6. Update the ratio

When the side is empty, the ratio is left as it was saved, and `ratio`
commands and resizes do nothing. Otherwise:

1. Start from the saved ratio, or the command-line ratio on the first pass.
2. If this is a `window_resize` drag (same conditions as drops), read the new
   ratio off the resized window's width. A side window gives
   `1 − width / inner`, and a main window gives `width / inner`. `inner` is the
   box's width minus one gap: the width main and the side share. If both a
   side and a main window were resized, the side window's width is used.
3. Apply a `ratio` command, if there is one. An amount that isn't a number adds 0.
4. Clamp the result between a low and a high limit:
   - **low** = main's narrowest allowed width / inner
   - **high** = 1 − the side's narrowest allowed width / inner

   A column's narrowest allowed width is 500 points, or the largest `minSize`
   width of any window in it if that's more. If the two columns' narrowest
   widths don't fit side by side, the ratio goes to the midpoint between the
   limits.

### 7. Place every window

| Arrangement | Main's frame | Side frames |
|---|---|---|
| One window in total | The full area: padding only, no gap. | — |
| Only main, with two or more windows stacked | The box. | — |
| Main and the side | The box's left part, `round(inner × ratio)` wide. | The rest of the box's width, after a gap. |

**Side heights**: each side window starts with an equal share of the box's
height, after removing a gap between each pair. Then any window shorter than
its `minSize` height is raised to it. The extra height is taken from the other
side windows, in proportion to how far each one is above its own minimum. If
there isn't enough to take, the column ends up taller than the box.

#### Maximize

`togglemax` puts the focused window over the full area: the whole display
except padding, with no gap. The other windows keep their frames and stay
behind it. The maximize ends when:

- `togglemax` runs again with the maximized window focused (running it with
  another tiled window focused moves the maximize to that window instead),
- the maximized window closes or leaves the display, or
- focus moves to another tiled window. Focusing a floating window doesn't
  end it.

### 8. Build the output

The layout saves main, the side, the ratio and the focused window into state.
Then it writes the frames, with the maximize applied, and adds `focus`,
`stacks` and `target` when they're set.

## Running it from a terminal

When stdin is a terminal instead of a pipe, the layout runs once against the
real desktop:

1. It runs `mimi tiling preview --input` to get the input mimi would send for
   each display (with `null` state, so the first-pass rules apply).
2. It runs the layout on each display's input.
3. It sends all the frames together to `mimi action apply_frames`.

```sh
./main-stacked.rb 0.6
```

This applies the layout to your windows right away. To see the frames without
moving anything, use `mimi tiling preview`.

To try a single pass by hand, pipe in one input object, written on one line:

```sh
echo '{"event":{"kind":"relayout"}, ...}' | ./main-stacked.rb
```

## Code map

| Piece | File | Job |
|---|---|---|
| `Arrangement` | `main-stacked.rb` | Main and side lists: rebuilding them from state, and the moves (stack, unstack, swap, move, insert, cycle, focus after close). It knows nothing about pixels. |
| `Geometry` | `main-stacked.rb` | Pixels: the width split, ratio limits, side heights, which side slot a point is in, and every frame. |
| `MainStacked` | `main-stacked.rb` | One pass: reads the input, runs steps 2–8, and builds the output. |
| `Tiling::Frame` | `tiling.rb` | An immutable rectangle with `inset`, `center` and rounding. |
| `Tiling::Padding` | `tiling.rb` | Default padding, the `padding` command, and looking up the padding at an edge. |
| `Tiling::Runner` | `tiling.rb` | The stdin/stdout loop, and terminal mode. |
| `Tiling.maximized` | `tiling.rb` | Maximize rules, shared by any layout. |
| `Tiling.fit` | `tiling.rb` | Raising sizes to their minimums, taking the extra from the others. |
| `Tiling.shown` | `tiling.rb` | Picking a stack's visible window. |

### Data flow in a pass

`MainStacked` sets these up once, in `initialize`, and never changes them:

| Variable | Holds |
|---|---|
| `@input`, `@event` | The input object and its `event`. |
| `@state` | Last pass's state. The pass writes into it as it goes (see below), and it becomes the output's `state`. |
| `@by_number` | The open windows, by number. |
| `@focused` | The window that had focus when the pass started. This is input. |
| `@renames` | `replaced`, as a map from old number to new. |

`call` then sets up three more, which every step after it can use:

| Variable | Holds | Step |
|---|---|---|
| `@full` | The full area. Applies a `padding` command to `state.padding` first. | 1 |
| `@geometry` | A `Geometry` for the box, from `geometry`. | 1 |
| `@arrangement` | Main and the side, rebuilt from `state.main` and `state.side` by `arrangement`. | 2 |

`@arrangement` is the only thing the steps change in place. Every other result
is a return value, so `call` shows where each one goes:

```ruby
focus = focus_from_command || focus_after_close  # 3–4: next/prev, else a neighbor of the closed window, or nil
run_move                                         # 4: stack, unstack, swap, move; changes @arrangement
target = apply_drops                             # 5: changes @arrangement; the last drop's target, or nil
ratio = adjust_ratio                             # 6
finish(focus:, target:, ratio:)                  # 7–8: writes state, builds the output
```

Four things to watch for:

- `@focused` is what had focus when the pass started. `focus` is what the
  layout asks mimi to focus next, and it goes in the output.
- `focus` is picked before `run_move`, so both picks see main as restored in
  step 2. No command both moves windows and changes focus.
- `apply_drops` reads the ratio from `state`, so it uses last pass's line
  between main and the side, not `ratio`.
- `state` is written in three places: `area` sets `padding`,
  `Tiling.maximized` sets `maximized`, and `finish` sets the rest.

Built-in defaults that only change by editing code:

| Setting | Where | Default |
|---|---|---|
| Narrowest column | `Geometry::MIN_WIDTH` | 500 points |
| Padding for each edge | `Tiling::Padding::DEFAULT` | 0 on every edge. A value can also be a hash from display index to points, to pad only some displays, for example `right: { 2 => 320 }`. |
