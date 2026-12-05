#!/usr/bin/env python3
"""A stackable master pane on the left, a column of windows on the right.

Usage: master-stacked.py [ratio]

Stacking: the master pane holds one or more windows in the same frame, and
only one shows at a time. The pane always keeps at least one window. With
[tiling.stackbar] enabled, mimi draws the others as cards behind it.

Ratio: the master pane's share of the width, 0.5 unless given. Neither side
gets narrower than MIN_WIDTH, or than the widest minimum mimi has learned for
a window on that side. With only the pane, it fills the display; a lone
window fills it without the gap.

Commands (mimi tiling cmd ...):
  stack           move the focused column window into the pane
  unstack         move the focused pane window to the bottom of the column
  next / prev     focus the next or previous window in the pane
  swap            trade the focused column window with the pane's shown window
  move up/down    move the focused column window up or down the column
  ratio +0.05     widen the pane; a negative value narrows it
  ratio reset     return to the ratio given on the command line
  togglemax       fill the display, gap and all, with the focused window until toggled off
                  or focus moves

Mouse (with tiling.relayout_on_drag):
  drag the edge between pane and column    set the ratio
  drop a column window on the pane         swap it in
  shift-drop a column window on the pane   stack it into the pane
  drop a column window in the column       move it to that row
"""

import sys

from rules import (
    area,
    clamp,
    command,
    fit,
    gap,
    maximised,
    min_sizes,
    modifiers,
    replaced,
    serve,
    shown,
    unmanaged_of,
    write_output,
)

RATIO = float(sys.argv[1]) if len(sys.argv) > 1 else 0.5
# Narrowest either side may get, in points, before a window's own minimum.
MIN_WIDTH = 500


def ratio_bounds(pane, column, inner, mins):
    """Return (low, high): the lowest and highest ratio that keep both sides usable.

    pane: window numbers in the master pane
    column: window numbers in the right-hand column
    inner: width shared by the two sides, the gap between them excluded
    mins: {number: (width, height)} from min_sizes()
    """
    pane_min = max([MIN_WIDTH] + [mins.get(n, (0.0, 0.0))[0] for n in pane])
    column_min = max([MIN_WIDTH] + [mins.get(n, (0.0, 0.0))[0] for n in column])
    low, high = pane_min / inner, 1 - column_min / inner
    if low > high:
        # Both minimums do not fit: split the shortfall evenly.
        low = high = (low + high) / 2
    return low, high


def swap_in(pane, column, inp, number):
    """Swap a column window with the pane's shown window; return the window swapped out.

    pane: window numbers in the master pane, changed in place
    column: window numbers in the column, changed in place
    inp: the layout input, to find the pane's shown window
    number: the column window to move into the pane
    """
    at = pane.index(shown(inp, pane))
    out, pane[at] = pane[at], number
    column[column.index(number)] = out
    return out


def column_heights(column, box, gap, mins):
    """Return each column row's height: an equal share, raised to its window's minimum.

    column: window numbers in the column, top to bottom
    box: the area being laid out, from area()
    gap: points between rows
    mins: {number: (width, height)} from min_sizes()
    """
    if not column:
        return []
    k = len(column)
    equal = (box["height"] - gap * (k - 1)) / k
    return fit([equal] * k, [mins.get(n, (0.0, 0.0))[1] for n in column])


def row_at(column, box, gap, mins, y):
    """Return the index of the column row that y falls in, clamped to the first and last.

    column, box, gap, mins: as for column_heights()
    y: vertical position in points
    """
    bottom = box["y"]
    for i, h in enumerate(column_heights(column, box, gap, mins)):
        bottom += h + gap
        if y < bottom:
            return i
    return len(column) - 1


def main(inp):
    """Lay out one display and print its frames, state and the pane's stack.

    inp: the layout input mimi sends for one display
    """
    GAP = gap(inp)
    state = inp.get("state") or {}
    windows = inp["windows"]
    if not windows:
        write_output([], None, unmanaged=unmanaged_of(inp))
        return

    box = area(inp, GAP, state)
    numbers = [w["number"] for w in windows]
    by_number = {w["number"]: w for w in windows}
    focused = numbers[inp["focused"]] if inp["focused"] >= 0 else None
    focus = None

    # The pane: remembered, renamed for replaced windows, pruned of closed
    # ones, else seeded with the focused window or the first.
    renames = replaced(inp)
    pane = [renames.get(n, n) for n in state.get("pane", [])]
    pane = [n for n in dict.fromkeys(pane) if n in by_number]
    if not pane:
        pane = [focused if focused is not None else numbers[0]]

    # The column's remembered order, kept the same way; new windows join the bottom.
    column = [renames.get(n, n) for n in state.get("column", [])]
    column = [n for n in dict.fromkeys(column) if n in by_number and n not in pane]
    column += [n for n in numbers if n not in pane and n not in column]

    # Commands. Each is tested on its own: an empty args list is falsy.
    in_pane = focused in pane
    move = command(inp, "move")
    if focused is not None:
        if command(inp, "stack") is not None and not in_pane:
            pane.append(focused)
            column.remove(focused)
        elif command(inp, "unstack") is not None and in_pane and len(pane) > 1:
            pane.remove(focused)
            column.append(focused)
        elif command(inp, "swap") is not None and not in_pane:
            swap_in(pane, column, inp, focused)
        elif move and move[0] in ("up", "down") and not in_pane:
            at = column.index(focused)
            to = at + (1 if move[0] == "down" else -1)
            if 0 <= to < len(column):
                column[at], column[to] = column[to], column[at]
        else:
            step = 0
            if command(inp, "next") is not None:
                step = 1
            elif command(inp, "prev") is not None:
                step = -1
            if step and len(pane) > 1:
                start = focused if in_pane else shown(inp, pane)
                focus = pane[(pane.index(start) + step) % len(pane)]

    # A maximised window's frame says nothing about the layout: ignore drags while one is up.
    maxed = renames.get(state.get("maximised"), state.get("maximised")) in by_number

    # A right-hand window dropped on the pane's side swaps in, or with shift
    # stacks in. Dropped on the column's side, it moves to the row it landed on.
    mins = min_sizes(inp)
    target = None
    if inp["event"]["kind"] == "window_move" and column and not maxed:
        boundary = box["x"] + (box["width"] - GAP) * state.get("ratio", RATIO)
        for number in inp["event"].get("windows", []):
            if number in pane or number not in by_number:
                continue
            f = by_number[number]["frame"]
            if f["x"] + f["width"] / 2 < boundary:
                if "shift" in modifiers(inp):
                    target = (shown(inp, pane), "stack")
                    column.remove(number)
                    pane.append(number)
                else:
                    target = (swap_in(pane, column, inp, number), "swap")
            else:
                row = row_at(column, box, GAP, mins, f["y"] + f["height"] / 2)
                if column[row] != number:
                    target = (column[row], "insert")
                    column.remove(number)
                    column.insert(row, number)

    # The ratio: remembered, read off a dragged edge, nudged by a command, clamped.
    ratio = state.get("ratio", RATIO)
    inner = box["width"] - GAP
    if inp["event"]["kind"] == "window_resize" and column and not maxed:
        dragged = inp["event"].get("windows", [])
        column_dragged = [d for d in dragged if d in column]
        pane_dragged = [d for d in dragged if d in pane]
        if column_dragged:
            ratio = 1 - by_number[column_dragged[0]]["frame"]["width"] / inner
        elif pane_dragged:
            ratio = by_number[pane_dragged[0]]["frame"]["width"] / inner
    args = command(inp, "ratio")
    if args and args[0] == "reset":
        ratio = RATIO
    elif args:
        try:
            ratio += float(args[0])
        except ValueError:
            pass
    if column:
        ratio = clamp(ratio, *ratio_bounds(pane, column, inner, mins))

    # A lone window fills the display, gap and all, as togglemax would.
    if not column and len(pane) == 1:
        box = area(inp, 0, state)

    # Frames: every pane window shares the pane's frame; the column splits the rest.
    pane_w = box["width"] if not column else int(inner * ratio)
    pane_frame = {
        "x": box["x"],
        "y": box["y"],
        "width": pane_w,
        "height": box["height"],
    }
    frames = [(n, dict(pane_frame)) for n in pane]

    x, y = box["x"] + pane_w + GAP, box["y"]
    column_w = inner - pane_w
    for n, h in zip(column, column_heights(column, box, GAP, mins)):
        frames.append((n, {"x": x, "y": y, "width": column_w, "height": h}))
        y += h + GAP

    stacks = []
    if len(pane) > 1:
        stacks.append({"windows": list(pane), "active": shown(inp, pane, focus)})

    state.update(pane=pane, column=column, ratio=ratio)
    write_output(
        maximised(inp, state, frames, area(inp, 0, state)),
        state,
        focus,
        unmanaged=unmanaged_of(inp, state),
        stacks=stacks,
        target=target,
    )


if __name__ == "__main__":
    serve(main)
