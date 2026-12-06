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
#   stack_next      focus the next window in main's stack
#   stack_prev      focus the previous window in main's stack
#   swap         trade the focused side window with the window shown in main
#   move up/down    move the focused side window up or down one place
#   ratio +0.05     widen main; a negative value narrows it
#   ratio reset     return to the ratio given on the command line
#   togglemax       fill the display with the focused window until toggled off
#                   or focus moves
#   padding <side> <points> | on | off | reset
#
# Mouse (with tiling.relayout_on_drag):
#   drag the edge between main and the side   set the ratio
#   drag a side window to main                swap it in
#   shift-drag a side window to main          stack it into main
#   drag a side window within the side        move it to where it landed

require 'json'
require 'open3'

# A rectangle in points: a window's frame or an area of a display
Frame = Data.define(:x, :y, :width, :height) do
  # Build a frame from a hash as mimi sends it
  def self.from(hash) = new(**hash.slice(*members))

  # Shrink the frame by the given points at each edge
  def inset(top, right, bottom, left)
    with(x: x + left, y: y + top, width: width - left - right, height: height - top - bottom)
  end

  # Find the frame's center, as [x, y]
  def center = [x + (width / 2.0), y + (height / 2.0)]

  # Round the frame to whole points, as a hash for the layout output
  def to_points = to_h.transform_values(&:round)
end

# One pass over one display's input: setup in initialize, the steps in call
class Pass
  # Narrowest a column may get, in points, unless an app's minimum overrides it
  MIN_WIDTH = 500
  # Points kept clear at each display edge; a hash keys them by display index
  PADDING = { top: 0, right: 0, bottom: 0, left: 0 }.freeze

  # Read the input and restore the areas, main and the side
  # input: one display's layout input
  # base_ratio: the ratio from the command line, used first and on `ratio reset`
  def initialize(input, base_ratio)
    @input = input
    @base_ratio = base_ratio

    # What happened: the event, and for commands the name and arguments
    @event = input[:event]
    @kind = @event[:kind]
    @command = @event[:name] if @kind == 'command'
    @args = @event.fetch(:args, [])

    # The open windows and focus. Focused-window commands need focus here.
    @by_number = input[:windows].to_h { [it[:number], it] }
    @focused = input[:windows][input[:focused]][:number] unless input[:focused].negative?
    @focused_command = @command if @focused

    # Last pass's state, with replaced windows followed to their new numbers
    @state = input[:state] || {}
    @renames = input.fetch(:replaced, []).to_h { [it[:was], it[:window]] }
    @was_main = @state.fetch(:main, []).map { current_number(it) }
    @was_side = @state.fetch(:side, []).map { current_number(it) }
    @was_focused = current_number(@state[:focused])
    @was_maximized = current_number(@state[:maximized])
    @was_ratio = @state.fetch(:ratio, base_ratio)

    # Steps 1-2: the areas to tile in, and main and the side rebuilt from state
    @gap = (input[:gap] || 0).to_f
    @full, @box = areas
    @main, @side = arrange
  end

  # Run each step in order; returns the layout output
  def call
    # An empty display resets to the base ratio
    return output([], nil) if @by_number.empty?

    focus = cycle_stack || focus_after_close
    # `padding`, `ratio`, `togglemax` act in areas, adjust_ratio, maximize
    case @focused_command
    when 'stack' then stack_focused
    when 'unstack' then unstack_focused
    when 'swap' then swap_focused
    when 'move' then move_focused
    end
    drag_target = handle_drags if @kind == 'window_move'
    ratio = adjust_ratio
    finish(focus, drag_target, ratio)
  end

  private

  # ==========================================================================
  # SETUP
  # ==========================================================================

  # Work out the full area (minus padding) and the box (minus the gap too)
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

  # Apply a `padding` command: `off`, `on`, `reset` or `<side> <points>`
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

  # Rebuild main and the side from state, dropping closed windows.
  # An emptied main takes the first side window; new windows join the side.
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

  # Step through main's stack for `stack_next` or `stack_prev`
  def cycle_stack
    step = { 'stack_next' => 1, 'stack_prev' => -1 }[@focused_command]
    return unless step && @main.size > 1

    from = @main.include?(@focused) ? @focused : shown
    @main[(@main.index(from) + step) % @main.size]
  end

  # Pick a neighbor of the closed focused window; nil leaves focus alone
  def focus_after_close
    gone = @was_focused
    return if gone.nil? || open?(gone)
    # Without a close event, no focus here means the window left and took it
    return if @kind != 'window_closed' && @focused.nil?

    if (at = @was_side.index(gone))
      @was_side[(at + 1)..].find { @side.include?(it) } || @was_side[...at].rfind { @side.include?(it) } || shown
    elsif (at = @was_main.index(gone))
      (@was_main[(at + 1)..] + @was_main[...at]).find { @main.include?(it) } || @main.first
    end
  end

  # Move the focused side window into main (`stack`)
  def stack_focused
    stack(@focused) if @side.include?(@focused)
  end

  # Move the focused main window to the side's bottom (`unstack`)
  def unstack_focused
    @side << @main.delete(@focused) if @main.include?(@focused) && @main.size > 1
  end

  # Trade the focused side window with the window shown in main (`swap`)
  def swap_focused
    swap(@focused, shown) if @side.include?(@focused)
  end

  # Move the focused side window up or down one place (`move up`, `move down`)
  def move_focused
    return unless @side.include?(@focused)

    at = @side.index(@focused)
    to = at + { 'up' => -1, 'down' => 1 }.fetch(@args.first, 0)
    @side[at], @side[to] = @side[to], @side[at] if to.between?(0, @side.size - 1)
  end

  # Act on dragged side windows; returns the last drag's target, or nil
  def handle_drags
    return unless dragging?

    # The line between main and the side is last pass's
    boundary = @box.x + (inner * @was_ratio)
    @event.fetch(:windows, []).filter_map do |number|
      next unless @side.include?(number)

      center_x, center_y = frame_of(number).center
      center_x < boundary ? drag_to_main(number) : drag_to_side(number, center_y)
    end.last
  end

  # Work out the ratio: remembered, dragged or commanded, then clamped
  def adjust_ratio
    return @was_ratio if @side.empty?

    ratio = ratio_from_resize || @was_ratio
    if @command == 'ratio'
      ratio = @args.first == 'reset' ? @base_ratio : ratio + Float(@args.first, exception: false).to_f
    end
    low = min_column_width(@main) / inner
    high = 1 - (min_column_width(@side) / inner)
    # Both minimums do not fit: split the shortfall evenly
    low = high = (low + high) / 2 if low > high
    ratio.clamp(low, high)
  end

  # Place every window, apply togglemax, save state, and build the output
  # focus: the window to focus, or nil
  # drag_target: the window a drag acted on, as {window, action}, or nil
  # ratio: main's share of the width
  def finish(focus, drag_target, ratio)
    main_width = (inner * ratio).round
    frames = @main.map { [it, main_frame(main_width)] } + side_frames(main_width)
    maximized = maximize
    frames = frames.map { |number, frame| [number, number == maximized ? @full : frame] }

    @state.update(main: @main, side: @side, ratio:, focused: focus || @focused, maximized:)
    stacks = @main.size > 1 ? [{ windows: @main.dup, active: shown(focus) }] : []
    output(frames, @state, focus:, stacks:, target: drag_target)
  end

  # ==========================================================================
  # HELPERS
  # ==========================================================================

  # Follow a replaced window, such as a native tab, to its new number
  def current_number(number) = @renames.fetch(number, number)

  # Check whether a window is open on this display
  def open?(number) = @by_number.key?(number)

  # Measure the width main and the side share, the gap between them excluded
  def inner = @box.width - @gap

  # Look up a window's frame as mimi sent it
  def frame_of(number) = Frame.from(@by_number[number][:frame])

  # Look up a window's learned minimum width, 0 when unknown
  def min_width(number) = @by_number[number].dig(:minSize, :width).to_f

  # Look up a window's learned minimum height, 0 when unknown
  def min_height(number) = @by_number[number].dig(:minSize, :height).to_f

  # Find a column's narrowest width: MIN_WIDTH or its widest window minimum
  def min_column_width(numbers) = [MIN_WIDTH, *numbers.map { min_width(it) }].max

  # Pick main's shown window: about to focus, else focused, else frontmost
  def shown(focus = nil)
    [focus, @focused].find { @main.include?(it) } || @main.min_by { @by_number[it][:order] || 0 }
  end

  # Move a side window into main
  def stack(number) = @main << @side.delete(number)

  # Trade a side window with out, a window in main
  def swap(number, out)
    @side[@side.index(number)] = out
    @main[@main.index(out)] = number
  end

  # Check whether drags act; a maximized window's frame isn't the layout
  def dragging? = !@side.empty? && !open?(@was_maximized)

  # Stack a window dragged to main if shift is held, else swap; returns target
  def drag_to_main(number)
    out = shown
    action = @event.fetch(:modifiers, []).include?('shift') ? 'stack' : 'swap'
    action == 'stack' ? stack(number) : swap(number, out)
    { window: out, action: }
  end

  # Move a window dragged within the side to its slot; nil if it didn't move
  def drag_to_side(number, center_y)
    bottom = @box.y
    at = side_heights.index { center_y < (bottom += it + @gap) } || (@side.size - 1)
    return if @side[at] == number

    target = { window: @side[at], action: 'insert' }
    @side.delete(number)
    @side.insert(at, number)
    target
  end

  # Read the ratio off a dragged edge, side window first; nil when none
  def ratio_from_resize
    return unless @kind == 'window_resize' && dragging?

    dragged = @event.fetch(:windows, [])
    if (number = dragged.find { @side.include?(it) })
      1 - (frame_of(number).width / inner)
    elsif (number = dragged.find { @main.include?(it) })
      frame_of(number).width / inner
    end
  end

  # Find main's frame: its part of the box, the whole box, or the full area
  def main_frame(main_width)
    if @side.any?
      @box.with(width: main_width)
    elsif @main.size == 1
      @full
    else
      @box
    end
  end

  # Stack the side's frames top to bottom, right of main
  def side_frames(main_width)
    y = @box.y
    @side.zip(side_heights).map do |number, height|
      frame = Frame.new(x: @box.x + main_width + @gap, y:, width: inner - main_width, height:)
      y += height + @gap
      [number, frame]
    end
  end

  # Share the box's height among the side's windows, each raised to its minimum
  def side_heights
    count = @side.size
    equal = (@box.height - (@gap * (count - 1))) / count
    fit([equal] * count, @side.map { min_height(it) })
  end

  # Find the window togglemax fills the display with, or nil.
  # It ends on the command again, a close, or focus moving to another window.
  def maximize
    current = @was_maximized
    return (current == @focused ? nil : @focused) if @focused_command == 'togglemax'
    return if !open?(current) || (@kind == 'window_focus' && @focused && @focused != current)

    current
  end

  # Raise each size to its minimum, taking the extra in proportion to spare
  def fit(sizes, mins)
    short = sizes.zip(mins).map { |size, min| [min - size, 0.0].max }
    spare = sizes.zip(mins, short).map { |size, min, lack| lack.positive? ? 0.0 : [size - min, 0.0].max }
    total = spare.sum
    take = [short.sum, total].min
    sizes.zip(short, spare).map { |size, lack, give| size + lack - (total.positive? ? take * give / total : 0) }
  end

  # Build the output object, rounding frames and leaving out empty extras
  def output(frames, state, **extra)
    extra[:unmanaged] = @input.fetch(:unmanaged, []).sort
    { frames: frames.map { |number, frame| { number:, frame: frame.to_points } },
      state:, **extra.reject { |_, value| value.nil? || value == [] } }
  end
end

# Runs the layout: per input line from mimi, or once from a terminal
module Runner
  module_function

  # Run a pass per input line until stdin closes, or once from a terminal
  def serve(ratio)
    return run_once(ratio) if $stdin.tty?

    # JSON is UTF-8 even when there's no locale, as under launchd
    $stdin.set_encoding(Encoding::UTF_8)
    $stdin.each_line do |line|
      next if line.strip.empty?

      $stdout.puts(JSON.generate(Pass.new(JSON.parse(line, symbolize_names: true), ratio).call))
      $stdout.flush
    end
  end

  # Lay out the desktop once from mimi's preview inputs and apply the frames
  def run_once(ratio)
    inputs = JSON.parse(mimi('tiling', 'preview', '--input'), symbolize_names: true)
    frames = inputs.flat_map { Pass.new(it, ratio).call[:frames] }
    mimi('action', 'apply_frames', stdin: JSON.generate(frames)) unless frames.empty?
  end

  # Run mimi, raising if it fails; returns what it printed
  def mimi(*args, stdin: '')
    stdout, status = Open3.capture2('mimi', *args, stdin_data: stdin)
    raise "mimi #{args.join(' ')} failed" unless status.success?

    stdout.force_encoding(Encoding::UTF_8)
  end
end

Runner.serve(ARGV.empty? ? 0.5 : Float(ARGV[0]))
