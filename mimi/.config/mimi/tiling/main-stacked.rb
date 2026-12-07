#!/usr/bin/env ruby
# frozen_string_literal: true

# A main area on the left that can stack windows, and the aux column of windows
# on the right. See README-main-stacked.md.
#
# Usage: main-stacked.rb [ratio=0.5] [top=0] [right=0] [bottom=0] [left=0]
#
# Reserved edges: points kept clear at a display edge for something other than
# tiled windows, such as a status bar: top=32. For one display only, give it
# its own [[tiling.layouts]].
#
# Stacking: main holds one or more windows in the same frame, and only one is
# shown at a time. Main always keeps at least one window. Requires
# [tiling.stackbar] to draw main's hidden windows.
#
# Ratio: main's share of the width, 0.5 unless given. Neither main nor aux
# gets narrower than MIN_WIDTH, or than the widest minimum mimi has learned for
# a window there. With only main, it fills the display; a lone window fills it
# without the gap.
#
# Closing: when the focused window closes, focus goes to a neighbor.
#   aux       the aux window below it, or above; main if aux is now empty
#   main      the next window in main's stack; if main is now empty, the first
#             aux window moves into it and takes focus
#
# Commands (mimi tiling cmd ...):
#   stack           move the focused aux window into main
#   unstack         move the focused window in main to the aux column's bottom
#   stack_next      focus the next window in main's stack
#   stack_prev      focus the previous window in main's stack
#   swap            trade the focused aux window with the main window, or the
#                   main window with the top aux window; focus stays in place
#   move up/down    move the focused aux window up or down one place
#   ratio +0.05     widen main; a negative value narrows it
#   ratio reset     return to the ratio given on the command line
#   togglemax       fill the display with the focused window until toggled off
#                   or focus moves
#   togglefloat     leave the focused window untiled where it is, or tile it
#                   again at the bottom of the aux column
#
# Mouse (with tiling.relayout_on_drag):
#   drag the edge between main and aux   set the ratio
#   drag an aux window to main           stack it into main
#   shift-drag an aux window to main     swap it in
#   drag an aux window up or down        move it to where it landed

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

# The layout's memory between passes, as saved in the output's state
State = Struct.new(:main, :aux, :floating, :ratio, :focused, :maximized)

# One pass over one display's input: the input read in initialize, the next
# state built and printed in call
class Pass
  # Narrowest a column may get, in points
  MIN_WIDTH = 500
  # The display edges, in the order Frame#inset takes them
  EDGES = %i[top right bottom left].freeze

  # Read the input and last pass's state; nothing here changes after
  # input: one display's layout input
  # base_ratio: the ratio of main vs aux (script arg)
  # reserved: points kept clear at each edge of the display (script args)
  def initialize(input, base_ratio, reserved)
    @base_ratio = base_ratio

    # What happened: the event or command
    @event = input[:event]
    @kind = @event[:kind]
    @command = @event[:name] if @kind == 'command'
    @args = @event.fetch(:args, [])

    # The open windows and focus
    @by_id = input[:windows].to_h { [it[:number], it] }
    @focused = input[:windows][input[:focused]][:number] unless input[:focused].negative?

    # Last pass's state
    state = input[:state] || {}
    # Native tabs are windows of their own with their own window IDs. When an
    # active tab changes, mimi reports the old window ID as "replaced".
    @selected_tab_changes = input.fetch(:replaced, []).to_h { [it[:was], it[:window]] }
    @was = State.new(
      main: state.fetch(:main, []).map { selected_tab_id(it) },
      aux: state.fetch(:aux, []).map { selected_tab_id(it) },
      floating: state.fetch(:floating, []).map { selected_tab_id(it) },
      ratio: state.fetch(:ratio, base_ratio),
      focused: selected_tab_id(state[:focused]),
      maximized: selected_tab_id(state[:maximized])
    ).freeze

    # Commands on the focused window; a floating one takes only togglefloat
    floats = @was.floating.include?(@focused)
    @focused_command = @command if @focused && (!floats || @command == 'togglefloat')

    # The usable area is the visible area minus reserved space; the content
    # area is the usable area minus the gap at each edge
    @gap = (input[:gap] || 0).to_f
    edges = EDGES.map { reserved.fetch(it, 0.0) }
    @usable = Frame.from(input[:display][:visible]).inset(*edges)
    @content = @usable.inset(@gap, @gap, @gap, @gap)
  end

  # Build the next state from the event, then the output from it
  def call
    # An empty display resets to the base ratio
    return { frames: [], state: nil } if @by_id.empty?

    @next = reconcile
    # `togglefloat` acts in reconcile, since it changes which windows tile
    case @focused_command
    when 'stack' then stack(@focused)
    when 'unstack' then unstack
    when 'swap' then focus = swap(@focused)
    when 'move' then move
    when 'stack_next' then focus = stack_step(1)
    when 'stack_prev' then focus = stack_step(-1)
    when 'togglemax' then toggle_max
    end
    change_ratio if @command == 'ratio'
    target = drag if @kind == 'window_move'
    resize if @kind == 'window_resize'
    focus ||= focus_after_close
    finish(focus, target)
  end

  private

  # ===========================================================================
  # RECONCILE
  # ===========================================================================

  # Start the next state from last pass's, dropping closed windows.
  # An emptied main takes the first aux window; new windows join aux.
  def reconcile
    floating = @was.floating.select { open?(it) }
    if @focused_command == 'togglefloat'
      floating = floating.include?(@focused) ? floating - [@focused] : floating + [@focused]
    end
    ids = @by_id.keys - floating
    main = @was.main & ids
    aux = @was.aux & ids
    focused = @focused unless floating.include?(@focused)
    main = [aux.first || focused || ids.first].compact if main.empty?
    aux -= main
    new = ids - main - aux
    State.new(main:, aux: aux + new, floating:, ratio: @was.ratio,
              maximized: kept_maximized(ids))
  end

  # Keep last pass's maximized window unless it closed, floats, or lost focus
  def kept_maximized(tiled)
    current = @was.maximized
    return unless tiled.include?(current)
    # Focus moved to another window here
    return if @kind == 'window_focus' && @focused && @focused != current

    current
  end

  # ===========================================================================
  # HANDLERS
  # ===========================================================================

  # Pick the next window in main's stack, or the previous for a step of -1
  def stack_step(step)
    return unless @next.main.size > 1

    from = stack_front(@next.main)
    @next.main[(@next.main.index(from) + step) % @next.main.size]
  end

  # Move an aux window into main's stack (`stack`, a drag to main)
  def stack(id)
    return unless @next.aux.include?(id)

    @next.aux.delete(id)
    @next.main << id
  end

  # Move the focused window in main to the aux column's bottom (`unstack`)
  def unstack
    return unless @next.main.include?(@focused) && @next.main.size > 1

    @next.main.delete(@focused)
    @next.aux << @focused
  end

  # Trade a window's place with its partner's: the main window, or the top
  # aux window for the main window (`swap`, a shift-drag)
  def swap(window)
    return if @next.aux.empty?

    in_main = @next.main.include?(window)
    partner = in_main ? @next.aux.first : stack_front(@next.main)
    aux_id, main_id = in_main ? [partner, window] : [window, partner]
    @next.aux[@next.aux.index(aux_id)] = main_id
    @next.main[@next.main.index(main_id)] = aux_id
    partner
  end

  # Move the focused aux window up or down one place (`move up`, `move down`)
  def move
    return unless @next.aux.include?(@focused)

    at = @next.aux.index(@focused)
    to = at + { 'up' => -1, 'down' => 1 }.fetch(@args.first, 0)
    @next.aux[at], @next.aux[to] = @next.aux[to], @next.aux[at] if to.between?(0, @next.aux.size - 1)
  end

  # Fill the display with the focused window, or stop if it does (`togglemax`)
  def toggle_max
    @next.maximized = @was.maximized == @focused ? nil : @focused
  end

  # Widen or narrow main, or return to the base ratio (`ratio`)
  def change_ratio
    return if @next.aux.empty?

    if @args.first == 'reset'
      @next.ratio = @base_ratio
    else
      @next.ratio += Float(@args.first, exception: false).to_f
    end
  end

  # Act on dragged aux windows; returns the last drag's target, or nil
  def drag
    return unless dragging?

    # The line between main and aux is last pass's
    boundary = @content.x + (inner * @was.ratio)
    @event.fetch(:windows, []).filter_map do |id|
      next unless @next.aux.include?(id)

      center_x, center_y = frame_of(id).center
      center_x < boundary ? drag_to_main(id) : drag_to_aux(id, center_y)
    end.last
  end

  # Swap a window dragged to main if shift is held, else stack; returns target
  def drag_to_main(id)
    out = stack_front(@next.main)
    if @event.fetch(:modifiers, []).include?('shift')
      swap(id)
      { window: out, action: 'swap' }
    else
      stack(id)
      { window: out, action: 'stack' }
    end
  end

  # Move a window dragged within aux to its slot; nil if it didn't move
  def drag_to_aux(id, center_y)
    # The slot the center is in, counting the gap below a slot as part of it
    at = ((center_y - @content.y) / (aux_height + @gap)).floor.clamp(0, @next.aux.size - 1)
    return if @next.aux[at] == id

    target = { window: @next.aux[at], action: 'insert' }
    @next.aux.delete(id)
    @next.aux.insert(at, id)
    target
  end

  # Take the ratio from a dragged edge, aux window first
  def resize
    return unless dragging?

    dragged = @event.fetch(:windows, [])
    if (id = dragged.find { @next.aux.include?(it) })
      @next.ratio = 1 - (frame_of(id).width / inner)
    elsif (id = dragged.find { @next.main.include?(it) })
      @next.ratio = frame_of(id).width / inner
    end
  end

  # Pick a neighbor of the closed focused window; nil leaves focus alone
  def focus_after_close
    gone = @was.focused
    return if gone.nil? || open?(gone)
    # The window moved off this display, taking focus with it
    return if @kind != 'window_closed' && @focused.nil?

    if (at = @was.aux.index(gone))
      # Nearest first: the windows below it, then the ones above
      below = @was.aux[(at + 1)..]
      above = @was.aux[...at].reverse
      # Main when aux is now empty
      (below + above).find { @next.aux.include?(it) } || stack_front(@next.main)
    elsif (at = @was.main.index(gone))
      # The rest of main's stack in order, from the window after it
      rest = @was.main[(at + 1)..] + @was.main[...at]
      # An emptied main took the first aux window in reconcile
      rest.find { @next.main.include?(it) } || @next.main.first
    end
  end

  # ===========================================================================
  # OUTPUT
  # ===========================================================================

  # Settle the ratio and focus, place every window, and build the output
  # focus: the window to focus, or nil
  # target: the window a drag acted on, as {window, action}, or nil
  def finish(focus, target)
    clamp_ratio
    @next.focused = focus || @focused
    main_width = (inner * @next.ratio).round
    frames = @next.main.to_h { [it, main_frame(main_width)] }.merge(aux_frames(main_width))
    frames[@next.maximized] = @usable if @next.maximized

    # Frames rounded to whole points; optional fields only when set
    output = {
      frames: frames.map { |id, frame| { number: id, frame: frame.to_points } },
      state: @next.to_h
    }
    output[:focus] = focus if focus
    output[:stacks] = [{ windows: @next.main.dup, active: stack_front(@next.main, focus) }] if @next.main.size > 1
    output[:target] = target if target
    output[:unmanaged] = @next.floating.sort if @next.floating.any?
    output
  end

  # Clamp the ratio so neither column is narrower than its minimum
  def clamp_ratio
    return if @next.aux.empty?

    low = min_column_width(@next.main) / inner
    high = 1 - (min_column_width(@next.aux) / inner)
    # Both minimums do not fit: split the shortfall evenly
    low = high = (low + high) / 2 if low > high
    @next.ratio = @next.ratio.clamp(low, high)
  end

  # Find main's frame: part of the content area, all of it, or the usable area
  def main_frame(main_width)
    if @next.aux.any?
      @content.with(width: main_width)
    elsif @next.main.size == 1
      @usable
    else
      @content
    end
  end

  # Stack the aux frames top to bottom, right of main, keyed by window ID
  def aux_frames(main_width)
    @next.aux.each_with_index.to_h do |id, at|
      y = @content.y + (at * (aux_height + @gap))
      [id, Frame.new(x: @content.x + main_width + @gap, y:, width: inner - main_width, height: aux_height)]
    end
  end

  # Divide the content area's height evenly among the aux windows
  def aux_height = (@content.height - (@gap * (@next.aux.size - 1))) / @next.aux.size

  # ===========================================================================
  # HELPERS
  # ===========================================================================

  # Lookups
  # ---------------------------------------------------------------------------
  # Find the window ID of the tab now selected in a window's tab group
  def selected_tab_id(id) = @selected_tab_changes.fetch(id, id)

  # Check whether a window is open on this display
  def open?(id) = @by_id.key?(id)

  # Look up a window's frame as mimi sent it
  def frame_of(id) = Frame.from(@by_id[id][:frame])

  # Look up a window's learned minimum width, 0 when unknown
  def min_width(id) = @by_id[id].dig(:minSize, :width).to_f

  # Pick a stack's front window: about to focus, else focused, else frontmost
  def stack_front(stack, focus = nil)
    [focus, @focused].find { stack.include?(it) } || stack.min_by { @by_id[it][:order] || 0 }
  end

  # Layout
  # ---------------------------------------------------------------------------
  # Measure the width main and aux share, the gap between them excluded
  def inner = @content.width - @gap

  # Find a column's narrowest width: MIN_WIDTH or its widest window minimum
  def min_column_width(ids) = [MIN_WIDTH, *ids.map { min_width(it) }].max

  # Check whether drags act; a maximized window's frame isn't the layout
  def dragging? = !@next.aux.empty? && !open?(@was.maximized)
end

# Runs the layout: per input line from mimi, or once from a terminal
module Runner
  module_function

  # Parse the command line's name=value pairs into the ratio and reserved edges
  def parse(args)
    options = args.to_h do |arg|
      name, value = arg.split('=', 2)
      known = value && (name == 'ratio' || Pass::EDGES.include?(name.to_sym))
      raise ArgumentError, "unknown argument: #{arg}" unless known

      [name.to_sym, Float(value)]
    end
    [options.delete(:ratio) || 0.5, options]
  end

  # Run a pass per input line until stdin closes, or once from a terminal
  def serve(&pass)
    return run_once(pass) if $stdin.tty?

    # JSON is UTF-8 even when there's no locale, as under launchd
    $stdin.set_encoding(Encoding::UTF_8)
    $stdin.each_line do |line|
      next if line.strip.empty?

      $stdout.puts(JSON.generate(pass.call(JSON.parse(line, symbolize_names: true))))
      $stdout.flush
    end
  end

  # Lay out the desktop once from mimi's preview inputs and apply the frames
  def run_once(pass)
    inputs = JSON.parse(mimi('tiling', 'preview', '--input'), symbolize_names: true)
    frames = inputs.flat_map { pass.call(it)[:frames] }
    mimi('action', 'apply_frames', stdin: JSON.generate(frames)) unless frames.empty?
  end

  # Run mimi, raising if it fails; returns what it printed
  def mimi(*args, stdin: '')
    stdout, status = Open3.capture2('mimi', *args, stdin_data: stdin)
    raise "mimi #{args.join(' ')} failed" unless status.success?

    stdout.force_encoding(Encoding::UTF_8)
  end
end

ratio, reserved = Runner.parse(ARGV)
Runner.serve { Pass.new(it, ratio, reserved).call }
