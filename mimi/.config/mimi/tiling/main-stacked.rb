#!/usr/bin/env ruby
# frozen_string_literal: true

# A main area on the left that can stack windows, and a column of side windows
# on the right. See README-main-stacked.md.
#
# Usage: main-stacked.rb [ratio]
#
# Stacking: main holds one or more windows in the same frame, and only one is
# shown at a time. Main always keeps at least one window. Requires
# [tiling.stackbar] to draw main's hidden windows.
#
# Ratio: main's share of the width, 0.5 unless given. Neither main nor the side
# gets narrower than MIN_WIDTH, or than the widest minimum mimi has learned for
# a window there. With only main, it fills the display; a lone window fills it
# without the gap.
#
# Closing: when the focused window closes, focus goes to a neighbor.
#   side      the side window below it, or above; main if the side is now empty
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
#   togglemax       fill the display with the focused window until toggled off
#                   or focus moves
#   padding <side> <points> | on | off | reset
#
# Mouse (with tiling.relayout_on_drag):
#   drag the edge between main and the side   set the ratio
#   drop a side window on main                swap it in
#   shift-drop a side window on main          stack it into main
#   drop a side window on the side            move it to where it landed

require 'json'
require 'open3'

# A rectangle in points: a window's frame or an area of a display.
Frame = Data.define(:x, :y, :width, :height) do
  # Build a frame from a hash as mimi sends it.
  def self.from(hash) = new(**hash.slice(*members))

  # Shrink the frame by the given points at each edge.
  def inset(top, right, bottom, left)
    with(x: x + left, y: y + top, width: width - left - right, height: height - top - bottom)
  end

  # Find the frame's center, as [x, y].
  def center = [x + (width / 2.0), y + (height / 2.0)]

  # Round the frame to whole points, as a hash for the layout output.
  def to_points = to_h.transform_values(&:round)
end

# One pass of the layout over one display's input. Setup restores the areas
# and main and the side; #call runs the steps that act on them.
class Pass
  # Narrowest main or the side may get, in points, unless a window there needs more.
  MIN_WIDTH = 500
  # Points kept clear at each display edge; a hash from display index to points pads only those displays.
  PADDING = { top: 0, right: 0, bottom: 0, left: 0 }.freeze

  # Read the input and restore the areas, main and the side.
  # input: one display's layout input
  # ratio: main's share of the width before any state, and for `ratio reset`
  def initialize(input, ratio)
    @input = input
    @ratio = ratio
    @event = input[:event]
    @kind = @event[:kind]
    @args = @event.fetch(:args, [])
    @command = @event[:name] if @kind == 'command'
    @state = input[:state] || {}
    @by_number = input[:windows].to_h { [it[:number], it] }
    @focused = input[:windows][input[:focused]][:number] unless input[:focused].negative?
    @renames = input.fetch(:replaced, []).to_h { [it[:was], it[:window]] }
    @was_main = @state.fetch(:main, []).map { rename(it) }
    @was_side = @state.fetch(:side, []).map { rename(it) }
    @gap = (input[:gap] || 0).to_f
    @full, @box = areas
    @main, @side = arrange
  end

  # Run each step in order; returns the layout output.
  def call
    # An empty display starts over: its state is dropped on purpose.
    return output([], nil) if @by_number.empty?

    focus = pick_focus
    run_command
    target = drop
    ratio = adjust_ratio
    finish(focus, target, ratio)
  end

  private

  # ==========================================================================
  # SETUP
  # ==========================================================================

  # Work out the full area (display minus padding) and the box (full minus the gap); returns [full, box].
  def areas
    apply_padding_command
    override = @state[:padding] || {}
    edges = PADDING.keys.map do |side|
      points = override[:off] ? 0 : override.fetch(side, PADDING[side])
      points = points.fetch(@input[:display][:index], 0) if points.is_a?(Hash)
      points.to_f
    end
    full = Frame.from(@input[:display][:visible]).inset(*edges)
    [full, full.inset(@gap, @gap, @gap, @gap)]
  end

  # Apply a `padding` command to state: `off`, `on`, `reset`, or `<side> <points>`.
  def apply_padding_command
    return unless @command == 'padding' && !@args.empty?

    override = (@state[:padding] ||= {})
    word, points, *rest = @args
    case word
    when 'reset' then override.clear
    when 'on', 'off' then override[:off] = word == 'off'
    when *PADDING.keys.map(&:to_s)
      value = Float(points, exception: false)
      override[word.to_sym] = value if value && rest.empty?
    end
  end

  # Rebuild main and the side from state, pruned to the open windows; returns [main, side].
  # An emptied main takes the first side window. New windows join the side's bottom.
  def arrange
    numbers = @by_number.keys
    main = @was_main & numbers
    main = [(@was_side & numbers).first || @focused || numbers.first].compact if main.empty?
    side = (@was_side & numbers) - main
    [main, side + (numbers - main - side)]
  end

  # ==========================================================================
  # STEPS
  # ==========================================================================

  # Pick the window to focus: next/prev along main's stack, else a neighbor of
  # the focused window if it closed; nil to leave focus alone.
  def pick_focus = cycle || focus_after_close

  # Pick the window `next` or `prev` focuses, from the focused window if it's in main, else the shown one.
  def cycle
    step = { 'next' => 1, 'prev' => -1 }[here]
    return unless step && @main.size > 1

    from = @main.include?(@focused) ? @focused : shown
    @main[(@main.index(from) + step) % @main.size]
  end

  # Pick a neighbor when the focused window closed: below it on the side, else
  # above, else main; or the next in main's stack.
  def focus_after_close
    # Without a close event, only refocus while focus is on this display: a window that left took focus along.
    gone = rename(@state[:focused])
    return if gone.nil? || open?(gone) || !(@kind == 'window_closed' || @focused)

    if (at = @was_side.index(gone))
      @was_side[(at + 1)..].find { @side.include?(it) } || @was_side[...at].rfind { @side.include?(it) } || shown
    elsif (at = @was_main.index(gone))
      (@was_main[(at + 1)..] + @was_main[...at]).find { @main.include?(it) } || @main.first
    end
  end

  # Run a command that moves the focused window: stack, unstack, swap, move.
  def run_command
    if @main.include?(@focused)
      @side << @main.delete(@focused) if here == 'unstack' && @main.size > 1
      return
    end

    case here
    when 'stack' then stack(@focused)
    when 'swap' then swap(@focused, shown)
    when 'move'
      at = @side.index(@focused)
      to = at + { 'up' => -1, 'down' => 1 }.fetch(@args.first, 0)
      @side[at], @side[to] = @side[to], @side[at] if to.between?(0, @side.size - 1)
    end
  end

  # Act on side windows dropped this pass, by where each one's center landed.
  # Returns the last drop's target, or nil when none acted.
  def drop
    return unless @kind == 'window_move' && dragging?

    # The line between main and the side is last pass's.
    boundary = @box.x + (inner * remembered_ratio)
    @event.fetch(:windows, []).filter_map do |number|
      next unless @side.include?(number)

      center_x, center_y = frame_of(number).center
      center_x < boundary ? drop_on_main(number) : drop_on_side(number, center_y)
    end.last
  end

  # Work out this pass's ratio: remembered, read off a dragged edge, nudged by
  # a `ratio` command, then clamped so neither column gets too narrow.
  def adjust_ratio
    ratio = remembered_ratio
    return ratio if @side.empty?

    ratio = ratio_from_resize || ratio
    if @command == 'ratio'
      ratio = @args.first == 'reset' ? @ratio : ratio + Float(@args.first, exception: false).to_f
    end
    low = widest(@main) / inner
    high = 1 - (widest(@side) / inner)
    # Both minimums do not fit: split the shortfall evenly.
    low = high = (low + high) / 2 if low > high
    ratio.clamp(low, high)
  end

  # Place every window, apply togglemax, save state, and build the output.
  # focus: the window to focus, or nil
  # target: the window a drop acted on, as {window, action}, or nil
  # ratio: main's share of the width
  def finish(focus, target, ratio)
    main_width = (inner * ratio).round
    frames = @main.map { [it, main_frame(main_width)] } + side_frames(main_width)
    maximized = maximize
    frames = frames.map { |number, frame| [number, number == maximized ? @full : frame] }

    @state.update(main: @main, side: @side, ratio:, focused: focus || @focused, maximized:)
    stacks = @main.size > 1 ? [{ windows: @main.dup, active: shown(focus) }] : []
    output(frames, @state, focus:, stacks:, target:)
  end

  # ==========================================================================
  # HELPERS
  # ==========================================================================

  # Follow a replaced window, such as a native tab brought to the front, to the one that took its place.
  def rename(number) = @renames.fetch(number, number)

  # Check whether a window is open on this display.
  def open?(number) = @by_number.key?(number)

  # Read the command that acts on the focused window, when a window here has focus.
  def here = (@command if @focused)

  # Read last pass's ratio, or the starting one on the first pass.
  def remembered_ratio = @state.fetch(:ratio, @ratio)

  # Measure the width main and the side share, the gap between them excluded.
  def inner = @box.width - @gap

  # Look up a window's frame as mimi sent it.
  def frame_of(number) = Frame.from(@by_number[number][:frame])

  # Look up a window's learned minimum, as [width, height].
  def min_size(number)
    size = @by_number[number][:minSize] || {}
    [size.fetch(:width, 0).to_f, size.fetch(:height, 0).to_f]
  end

  # Find the narrowest a column may get: MIN_WIDTH, or its widest window minimum.
  def widest(numbers) = [MIN_WIDTH, *numbers.map { min_size(it)[0] }].max

  # Pick main's visible window: the one about to be focused, else the focused one, else the frontmost.
  def shown(focus = nil)
    [focus, @focused].find { @main.include?(it) } || @main.min_by { @by_number[it][:order] || 0 }
  end

  # Move a side window into main.
  def stack(number) = @main << @side.delete(number)

  # Trade a side window with out, a window in main.
  def swap(number, out)
    @side[@side.index(number)] = out
    @main[@main.index(out)] = number
  end

  # Check whether drags act this pass. A maximized window's frame says nothing about the layout.
  def dragging? = !@side.empty? && !open?(rename(@state[:maximized]))

  # Stack a dropped window into main with shift held, else swap it in; returns the target.
  def drop_on_main(number)
    out = shown
    if @event.fetch(:modifiers, []).include?('shift')
      stack(number)
      { window: out, action: 'stack' }
    else
      swap(number, out)
      { window: out, action: 'swap' }
    end
  end

  # Move a dropped window to the side slot its center landed in; returns the
  # target, or nil when it landed in its own slot.
  def drop_on_side(number, center_y)
    bottom = @box.y
    at = side_heights.index { center_y < (bottom += it + @gap) } || (@side.size - 1)
    return if @side[at] == number

    target = { window: @side[at], action: 'insert' }
    @side.delete(number)
    @side.insert(at, number)
    target
  end

  # Read the ratio off a dragged edge: a side window's width first, else main's; nil when none.
  def ratio_from_resize
    return unless @kind == 'window_resize' && dragging?

    dragged = @event.fetch(:windows, [])
    if (number = dragged.find { @side.include?(it) })
      1 - (frame_of(number).width / inner)
    elsif (number = dragged.find { @main.include?(it) })
      frame_of(number).width / inner
    end
  end

  # Find main's frame: the box's left part, the box alone, or the full area for a lone window.
  def main_frame(main_width)
    if @side.any?
      @box.with(width: main_width)
    elsif @main.size == 1
      @full
    else
      @box
    end
  end

  # Stack the side's frames top to bottom, right of main.
  def side_frames(main_width)
    y = @box.y
    @side.zip(side_heights).map do |number, height|
      frame = Frame.new(x: @box.x + main_width + @gap, y:, width: inner - main_width, height:)
      y += height + @gap
      [number, frame]
    end
  end

  # Share the box's height among the side's windows, each raised to its minimum.
  def side_heights
    count = @side.size
    equal = (@box.height - (@gap * (count - 1))) / count
    fit([equal] * count, @side.map { min_size(it)[1] })
  end

  # Find the window togglemax fills the display with, or nil. It ends on the
  # command again, when the window goes away, or when focus moves to another tiled window.
  def maximize
    current = rename(@state[:maximized])
    return (current == @focused ? nil : @focused) if @command == 'togglemax' && @focused
    return if !open?(current) || (@kind == 'window_focus' && @focused && @focused != current)

    current
  end

  # Raise each size to its minimum, taking the extra from the rest in proportion to their spare.
  def fit(sizes, mins)
    short = sizes.zip(mins).map { |size, min| [min - size, 0.0].max }
    spare = sizes.zip(mins, short).map { |size, min, lack| lack.positive? ? 0.0 : [size - min, 0.0].max }
    total = spare.sum
    take = [short.sum, total].min
    sizes.zip(short, spare).map { |size, lack, give| size + lack - (total.positive? ? take * give / total : 0) }
  end

  # Build the output object, rounding frames and leaving out empty extras.
  def output(frames, state, **extra)
    extra[:unmanaged] = @input.fetch(:unmanaged, []).sort
    { frames: frames.map { |number, frame| { number:, frame: frame.to_points } },
      state:, **extra.reject { |_, value| value.nil? || value == [] } }
  end
end

# Runs the layout: once per input object from mimi, or once against the desktop
# when started from a terminal.
module Runner
  module_function

  # Run a pass on every input line until stdin closes, or on the desktop from a terminal.
  def serve(ratio)
    return run_once(ratio) if $stdin.tty?

    # JSON is UTF-8 even when there's no locale, as under launchd.
    $stdin.set_encoding(Encoding::UTF_8)
    $stdin.each_line do |line|
      next if line.strip.empty?

      $stdout.puts(JSON.generate(Pass.new(JSON.parse(line, symbolize_names: true), ratio).call))
      $stdout.flush
    end
  end

  # Lay out the desktop once on mimi's preview inputs, then apply every frame together.
  def run_once(ratio)
    inputs = JSON.parse(mimi('tiling', 'preview', '--input'), symbolize_names: true)
    frames = inputs.flat_map { Pass.new(it, ratio).call[:frames] }
    mimi('action', 'apply_frames', stdin: JSON.generate(frames)) unless frames.empty?
  end

  # Run mimi, raising if it fails; returns what it printed.
  def mimi(*args, stdin: '')
    stdout, status = Open3.capture2('mimi', *args, stdin_data: stdin)
    raise "mimi #{args.join(' ')} failed" unless status.success?

    stdout.force_encoding(Encoding::UTF_8)
  end
end

Runner.serve(ARGV.empty? ? 0.5 : Float(ARGV[0]))
