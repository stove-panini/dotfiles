# main-aux

A mimi tiling layout: one **main** window on the left, and **aux** on the right as a column or as a deck of cards.

```
┌────────────────────────┬───────────────┐
│                        │     aux 1     │
│                        ├───────────────┤
│          main          │     aux 2     │
│                        ├───────────────┤
│                        │     aux 3     │
└────────────────────────┴───────────────┘
 <──── ratio × width ───>
```

## Setup

Needs Ruby 4.0 or later. In `~/.config/mimi/config.toml`:

```toml
[tiling]
layout = "~/.config/mimi/tiling/main-aux.rb ratio=0.5"

[tiling.stackbar]
enabled = true
```

The deck needs the stackbar. Arguments are `name=value` pairs:

| Argument | Default | Meaning |
|---|---|---|
| `ratio` | 0.5 | Main's share of the width. |
| `top`, `right`, `bottom`, `left` | 0 | Points kept clear at a display edge. |

## Commands

| Command | Does |
|---|---|
| `swap` | Trades the focused window with main, or main with the first aux window or the active card. |
| `move up`, `move down` | Reorders aux. |
| `toggledeck` | Shows aux as a deck or a column. |
| `stack_next`, `stack_prev` | Focuses the next or previous card in the deck. |
| `ratio +0.05`, `ratio -0.05`, `ratio reset` | Widens, narrows or resets main. |
| `togglefloat` | Floats the focused window, or tiles it at the bottom of aux. |

New windows join the bottom of aux. When main closes or floats, the first aux window takes its place.

## Mouse

With `tiling.relayout_on_drag`: drag the column edge to set the ratio, drag a window across the edge to swap it with main or the aux window it lands on, or drag within the aux column to reorder it.
