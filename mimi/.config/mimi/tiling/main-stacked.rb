#!/usr/bin/env ruby
# frozen_string_literal: true

# A main area on the left that can stack windows, and a column of side windows on the right.
#
# Usage: main-stacked.rb [ratio]
#
# Stacking: main holds one or more windows in the same frame, and only one is
# shown at a time. Main always keeps at least one window. The layout requires
# [tiling.stackbar], which draws main's other windows as cards behind the
# window shown in main; without it, stacked windows are invisible.
#
# Ratio: main's share of the width, 0.5 unless given. Neither main nor the side
# gets narrower than Geometry::MIN_WIDTH, or than the widest minimum mimi has
# learned for a window there. With only main, it fills the display; a lone
# window fills it without the gap.
#
# Closing: when the focused window closes, focus goes to a neighbor.
#   side      the side window below it, or above if it was at the bottom;
#             main if the side is now empty
#   main      the next window in main's stack; if main is now empty, the first
#             side window moves into it and takes focus
#
# Commands (mimi tiling cmd ...):
#   stack           move the focused side window into main
#   unstack         move the focused window in main to the bottom of the side
#   next / prev     focus the next or previous window in main
#   swap            trade the focused side window with the window shown in main
#   move up/down    move the focused side window up or down one place
#   ratio +0.05     widen main; a negative value narrows it
#   ratio reset     return to the ratio given on the command line
#   togglemax       fill the display, gap included, with the focused window until
#                   toggled off or focus moves
#
# Mouse (with tiling.relayout_on_drag):
#   drag the edge between main and the side   set the ratio
#   drop a side window on main                swap it in
#   shift-drop a side window on main          stack it into main
#   drop a side window on the side            move it to where it landed

require_relative 'tiling'

# Main and the side: which windows each holds, in order, and the moves
# between them.
class Arrangement
  attr_reader :main, :side

  # Restore main and the side from state, pruned to the open windows. An
  # emptied main takes the first side window, else fallback. New windows join
  # the bottom of the side.
  # was_main, was_side: the lists state remembered, renamed for replaced windows
  # numbers: the open windows, in mimi's order
  # fallback: the window a new main starts with
  def initialize(was_main, was_side, numbers, fallback)
    @was_main = was_main
    @was_side = was_side
    @main = was_main & numbers
    @main = [(was_side & numbers).first || fallback] if @main.empty?
    @side = (was_side & numbers) - @main
    @side += numbers - @main - @side
  end

  # Check whether a window is in main.
  def in_main?(number) = @main.include?(number)

  # Check whether main holds the only window.
  def lone? = @side.empty? && @main.size == 1

  # Pick the window to focus after the focused one closed: the side window
  # below it, else above, else the window shown in main; or the next in main's
  # stack, else the promoted side window. Nil when the closed window was in
  # neither list.
  # gone: the closed window
  # shown_in_main: the window shown in main
  def focus_after_close(gone, shown_in_main)
    if (at = @was_side.index(gone))
      @was_side[(at + 1)..].find { @side.include?(it) } ||
        @was_side[...at].rfind { @side.include?(it) } ||
        shown_in_main
    elsif (at = @was_main.index(gone))
      (@was_main[(at + 1)..] + @was_main[...at]).find { @main.include?(it) } || @main.first
    end
  end

  # Move a side window into main.
  def stack(number)
    @side.delete(number)
    @main << number
  end

  # Move a window in main to the bottom of the side, unless it is main's last.
  def unstack(number)
    return unless @main.size > 1

    @main.delete(number)
    @side << number
  end

  # Trade a side window with out, a window in main.
  def swap(number, out)
    @main[@main.index(out)] = number
    @side[@side.index(number)] = out
  end

  # Move a side window up (step -1) or down (step 1) one place, if there is room.
  def move(number, step)
    at = @side.index(number)
    to = at + step
    @side[at], @side[to] = @side[to], @side[at] if to.between?(0, @side.size - 1)
  end

  # Move a side window to a place.
  def insert(number, at)
    @side.delete(number)
    @side.insert(at, number)
  end

  # Find the window in main step places along from start, wrapping around.
  def cycle(start, step) = @main[(@main.index(start) + step) % @main.size]
end

# Where main and the side go: the split of the width, the side windows'
# heights, and every window's frame.
class Geometry
  # Narrowest main or the side may get, in points, unless a window there needs more.
  MIN_WIDTH = 500

  # Hold the area being laid out, the gap, and the learned minimums from Tiling.min_sizes.
  def initialize(box, gap, min_sizes)
    @box = box
    @gap = gap
    @min_sizes = min_sizes
  end

  # Measure the width main and the side share, the gap between them excluded.
  def inner = @box.width - @gap

  # Find the x where main ends at a ratio.
  def boundary(ratio) = @box.x + (inner * ratio)

  # Find the lowest and highest ratio that keep main and the side usable; returns [low, high].
  def ratio_bounds(main, side)
    low = widest(main) / inner
    high = 1 - (widest(side) / inner)
    # Both minimums do not fit: split the shortfall evenly.
    low = high = (low + high) / 2 if low > high
    [low, high]
  end

  # Find the index of the side window whose place center_y falls in, clamped
  # to the first and last.
  def index_at(side, center_y)
    bottom = @box.y
    side_heights(side).each_with_index do |height, at|
      bottom += height + @gap
      return at if center_y < bottom
    end
    side.size - 1
  end

  # Place every window: main's windows share one frame, the side splits the
  # rest of the width, and a lone window fills full. Returns [number, Frame] pairs.
  # arrangement: main and the side
  # ratio: main's share of the width
  # full: the display's area without the gap
  def frames(arrangement, ratio, full)
    box = arrangement.lone? ? full : @box
    main_frame = arrangement.side.empty? ? box : box.with(width: main_width(ratio))
    arrangement.main.map { [it, main_frame] } + side_frames(arrangement.side, ratio)
  end

  private

  # Find the narrowest main or the side may get: MIN_WIDTH, or its widest window minimum.
  def widest(numbers) = [MIN_WIDTH, *numbers.map { min_size(it)[0] }].max

  # Look up a window's learned minimum, as [width, height].
  def min_size(number) = @min_sizes.fetch(number, [0.0, 0.0])

  # Measure main's width in whole points.
  def main_width(ratio) = (inner * ratio).round

  # Stack the side's frames top to bottom, right of main.
  def side_frames(side, ratio)
    x = @box.x + main_width(ratio) + @gap
    width = inner - main_width(ratio)
    y = @box.y
    side.zip(side_heights(side)).map do |number, height|
      frame = Tiling::Frame.new(x:, y:, width:, height:)
      y += height + @gap
      [number, frame]
    end
  end

  # Share the height among the side's windows, each raised to its minimum.
  def side_heights(side)
    return [] if side.empty?

    count = side.size
    equal = (@box.height - (@gap * (count - 1))) / count
    Tiling.fit([equal] * count, side.map { min_size(it)[1] })
  end
end

# One pass of the layout over one display's input: #call runs each phase in
# order, then builds the output.
class MainStacked
  include Tiling

  RATIO = ARGV.empty? ? 0.5 : Float(ARGV[0])
  # Commands that move windows, and the method that runs each.
  MOVES = { 'stack' => :stack, 'unstack' => :unstack, 'swap' => :swap, 'move' => :move }.freeze
  # Commands that cycle focus through main's stack, and which way each goes.
  CYCLES = { 'next' => 1, 'prev' => -1 }.freeze
  # Directions for `move`, and the step along the side for each.
  STEPS = { 'up' => -1, 'down' => 1 }.freeze

  # Set up a pass over one display's input.
  def initialize(input)
    @input = input
    @event = input[:event]
    @state = input[:state] || {}
    @by_number = input[:windows].to_h { [it[:number], it] }
    @focused = focused_number(input)
    @renames = replaced(input)
  end

  # Run the pass; returns the layout output.
  def call
    # An empty display starts over: its state is dropped on purpose.
    return output([], nil, unmanaged: unmanaged_of(@input)) if @by_number.empty?

    @full = area(@input, 0.0, @state)
    @geometry = geometry
    @arrangement = arrangement
    # Pick focus before run_move changes main. A pass runs next/prev or a move, never both.
    focus = focus_from_command || focus_after_close
    run_move
    target = apply_drops
    ratio = adjust_ratio
    finish(focus:, target:, ratio:)
  end

  private

  # Build the Geometry for the full area inset by the gap.
  def geometry
    spacing = gap(@input)
    box = @full.inset(top: spacing, right: spacing, bottom: spacing, left: spacing)
    Geometry.new(box, spacing, min_sizes(@input))
  end

  # Rebuild main and the side from state and the open windows.
  def arrangement
    numbers = @by_number.keys
    Arrangement.new(remembered(:main), remembered(:side), numbers, @focused || numbers.first)
  end

  # Read a window list from state, renamed for replaced windows.
  def remembered(key) = @state.fetch(key, []).map { rename(it) }

  # Read last pass's ratio, or the command line's on the first pass.
  def remembered_ratio = @state.fetch(:ratio, RATIO)

  # Follow a replaced window to the one that took its place.
  def rename(number) = @renames.fetch(number, number)

  # Check whether a window is open on this display.
  def open?(number) = @by_number.key?(number)

  # Look up a window's frame.
  def frame_of(number) = Frame.from(@by_number[number][:frame])

  # Check whether the focused window is in main.
  def focused_in_main? = @arrangement.in_main?(@focused)

  # Look up the window shown in main.
  def shown_in_main = shown(@input, @arrangement.main)

  # Pick a neighbor to focus when the focused window closed; nil otherwise.
  # Without a close event, only do so while focus is on this display: a window
  # that left with focus moved to another display.
  def focus_after_close
    gone = rename(@state[:focused])
    return if gone.nil? || open?(gone)
    return unless @event[:kind] == 'window_closed' || @focused

    @arrangement.focus_after_close(gone, shown_in_main)
  end

  # ==========================================================================
  # COMMANDS
  # ==========================================================================

  # Look up the event's command in a table, when a window here has focus.
  def command_in(table) = (table[@event[:name]] if @event[:kind] == 'command' && @focused)

  # Pick the window `next` or `prev` focuses: the one along main's stack from
  # the focused window, else from the window shown in main. Nil when there's no
  # such command or main holds one window.
  def focus_from_command
    step = command_in(CYCLES)
    return unless step && @arrangement.main.size > 1

    @arrangement.cycle(focused_in_main? ? @focused : shown_in_main, step)
  end

  # Run the event's command on @arrangement, when it is one of MOVES.
  def run_move
    handler = command_in(MOVES)
    send(handler, @event.fetch(:args, [])) if handler
  end

  # Move the focused side window into main.
  def stack(_args)
    @arrangement.stack(@focused) unless focused_in_main?
  end

  # Move the focused window in main to the bottom of the side.
  def unstack(_args)
    @arrangement.unstack(@focused) if focused_in_main?
  end

  # Trade the focused side window with the window shown in main.
  def swap(_args)
    @arrangement.swap(@focused, shown_in_main) unless focused_in_main?
  end

  # Move the focused side window up or down one place, as args.first says.
  def move(args)
    step = STEPS[args.first]
    @arrangement.move(@focused, step) if step && !focused_in_main?
  end

  # ==========================================================================
  # DRAGS
  # ==========================================================================

  # A drag moves or resizes a window; a drop is where a moved window lands.

  # Check whether a window is maximized. Its frame says nothing about the
  # layout, so drags are ignored while one is up.
  def maxed? = open?(rename(@state[:maximized]))

  # Check whether this pass is a drag that the layout acts on.
  def dragged?(kind) = @event[:kind] == kind && !@arrangement.side.empty? && !maxed?

  # Act on the side windows dropped this pass, changing @arrangement. Returns
  # the last drop's target, or nil when none acted.
  def apply_drops
    return unless dragged?('window_move')

    boundary = @geometry.boundary(remembered_ratio)
    @event.fetch(:windows, []).filter_map do |number|
      drop(number, boundary) if open?(number) && !@arrangement.in_main?(number)
    end.last
  end

  # Act on one dropped window, on main or the side by where its center landed.
  # Returns the target, or nil when the drop did nothing.
  # number: the dropped window
  # boundary: the x where main ends
  def drop(number, boundary)
    center_x, center_y = frame_of(number).center
    center_x >= boundary ? drop_on_side(number, center_y) : drop_on_main(number)
  end

  # Stack a dropped window into main with shift held, else swap it in; returns the target.
  def drop_on_main(number)
    shown = shown_in_main
    if modifiers(@input).include?('shift')
      @arrangement.stack(number)
      { window: shown, action: 'stack' }
    else
      @arrangement.swap(number, shown)
      { window: shown, action: 'swap' }
    end
  end

  # Move a dropped window to where its center landed on the side; returns the
  # target, or nil when it landed in its own place.
  def drop_on_side(number, center_y)
    at = @geometry.index_at(@arrangement.side, center_y)
    there = @arrangement.side[at]
    return if there == number

    @arrangement.insert(number, at)
    { window: there, action: 'insert' }
  end

  # Read the ratio off a dragged edge; nil when no edge was dragged.
  def ratio_from_resize
    return unless dragged?('window_resize')

    dragged = @event.fetch(:windows, [])
    side_dragged = dragged.find { @arrangement.side.include?(it) }
    return 1 - width_share(side_dragged) if side_dragged

    main_dragged = dragged.find { @arrangement.in_main?(it) }
    width_share(main_dragged) if main_dragged
  end

  # Measure a window's width as a share of the width main and the side split.
  def width_share(number) = frame_of(number).width / @geometry.inner

  # ==========================================================================
  # RATIO AND OUTPUT
  # ==========================================================================

  # Work out this pass's ratio: remembered, read off a dragged edge, nudged by
  # a command, then clamped.
  def adjust_ratio
    ratio = remembered_ratio
    return ratio if @arrangement.side.empty?

    ratio = ratio_from_command(ratio_from_resize || ratio)
    ratio.clamp(*@geometry.ratio_bounds(@arrangement.main, @arrangement.side))
  end

  # Apply a `ratio` command, when the event is one, to the ratio.
  def ratio_from_command(ratio)
    case command(@input, 'ratio')
    in ['reset', *] then RATIO
    in [amount, *] then ratio + Float(amount, exception: false).to_f
    else ratio
    end
  end

  # Save state and build the output: frames, maximize applied, and main's stack.
  # focus: the window to focus, or nil to leave focus alone
  # target: the window a drop acted on, as {window, action}, or nil
  # ratio: main's share of the width
  def finish(focus:, target:, ratio:)
    @state.update(main: @arrangement.main, side: @arrangement.side, ratio:, focused: focus || @focused)
    output(
      maximized(@input, @state, @geometry.frames(@arrangement, ratio, @full), @full),
      @state,
      focus:, unmanaged: unmanaged_of(@input, @state), stacks: stacks(focus), target:
    )
  end

  # Describe main's stack for mimi's stackbar, when it holds more than one window.
  def stacks(focus)
    main = @arrangement.main
    main.size > 1 ? [{ windows: main.dup, active: shown(@input, main, focus) }] : []
  end
end

Tiling.serve { MainStacked.new(it).call }
