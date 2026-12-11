#!/usr/bin/env ruby
# frozen_string_literal: true

# A mimi tiling layout: a main area on the left that stacks windows, and an aux column on the right. Needs
# [tiling.stackbar]. Setup, features and the mouse actions are in README-main-stacked.md.
#
# Usage: main-stacked.rb [ratio=0.5] [top=0] [right=0] [bottom=0] [left=0]
# Commands: stack, unstack, stack_next, stack_prev, swap, move up|down, ratio +0.05|-0.05|reset, togglemax, togglefloat

require "json"
require "open3"

# Script defaults for ratio and reserved edges.
DEFAULTS = {ratio: 0.5, top: 0.0, right: 0.0, bottom: 0.0, left: 0.0}.freeze

# Narrowest a column may get, in points.
MIN_WIDTH = 500

# A rectangle in points: a window's frame or an area of a display.
#
# @attr_reader x [Numeric] the left edge
# @attr_reader y [Numeric] the top edge
# @attr_reader width [Numeric]
# @attr_reader height [Numeric]
Rect = Data.define(:x, :y, :width, :height) do
  # Builds a rect from a rectangle hash in mimi's JSON, such as a window's frame.
  #
  # @param raw [Hash{Symbol => Numeric}] a rectangle from mimi's JSON; keys other than x, y, width and height are ignored
  def self.from(raw) = new(**raw.slice(*members))

  # Shrinks the rect by the given points at each edge.
  def inset(top, right, bottom, left)
    with(x: x + left, y: y + top, width: width - left - right, height: height - top - bottom)
  end

  # Finds the rect's center, as [x, y].
  def center = [x + (width / 2.0), y + (height / 2.0)]

  # Rounds the rect to whole points for the layout output.
  #
  # @return [Hash{Symbol => Integer}] x, y, width and height
  def to_points = to_h.transform_values(&:round)
end

# The fields State and Output share: the layout's memory between passes, saved in the output's state.
STATE_FIELDS = %i[main aux floating maximized focused ratio].freeze

# Last pass's state, read-only.
#
# @attr_reader main [Array<Integer>] window ids in main's stack, in stack order
# @attr_reader aux [Array<Integer>] window ids in the aux column, top to bottom
# @attr_reader floating [Array<Integer>] window ids left untiled
# @attr_reader maximized [Integer, nil] the window filling the display
# @attr_reader focused [Integer, nil] the focused window
# @attr_reader ratio [Float] main's share of the width
State = Data.define(*STATE_FIELDS)

# This pass's state, built up as the pass runs. Its first fields are STATE_FIELDS, as documented on State; the last two
# are for mimi.
#
# @attr to_focus [Integer, nil] a window to focus now; nil leaves focus alone
# @attr to_highlight [Hash, nil] during a drag into main, the stack's window for mimi to highlight, sent as target:
#   {window: id, action: "stack"}
Output = Struct.new(*STATE_FIELDS, :to_focus, :to_highlight)

# One display's input, read-only all the way down.
#
# @attr_reader event [Hash{Symbol => Object}] the event or command
# @attr_reader kind [String] the event's kind, such as "command" or "window_focus"
# @attr_reader command [String, nil] the command's name; nil unless the event is a command
# @attr_reader args [Array] the command's arguments
# @attr_reader by_id [Hash{Integer => Hash}] the open windows, keyed by window id
# @attr_reader focused [Integer, nil] the focused window
# @attr_reader gap [Float] points between windows, and around them at the usable area's edges
# @attr_reader usable [Rect] the display's visible area minus the reserved edges
# @attr_reader content [Rect] the usable area minus the gap at each edge
# @attr_reader was [State] last pass's state, with replaced tab ids updated
# @attr_reader base_ratio [Float] the ratio from the script arguments, for `ratio reset`
Input = Data.define(
  # General
  :event, :kind, :command, :args, :by_id, :focused, :gap, :usable, :content,
  # This layout (main-stacked)
  :was, :base_ratio
) do
  # Builds the input from one display's parsed JSON.
  #
  # @param options [Hash{Symbol => Float}] the script arguments, as Runner.parse returns them
  def self.from(raw, options)
    event = raw[:event]
    kind = event[:kind]
    args = event.fetch(:args, []).freeze

    # Turns an array of hashes containing window info into a hash keyed by the window's ID:
    # [{number: 41, ...}, {number: 99, ...}] -> {41: {}, 99: {}}.
    by_id = raw[:windows].to_h { [it[:number], it] }.freeze

    # Each tab in a tabbed window has its own window ID. Simplify mimi's "replaced" array to a hash:
    # [{was: 50, window: 63}] -> {50: 63}.
    replaced = raw.fetch(:replaced, []).to_h { [it[:was], it[:window]] }.freeze

    # Last pass's state, with replaced tab ids updated.
    prev_state = raw[:state] || {main: [], aux: [], floating: [], ratio: options[:ratio]}
    was = State.new(
      main: prev_state[:main].map { replaced[it] || it }.freeze,
      aux: prev_state[:aux].map { replaced[it] || it }.freeze,
      floating: prev_state[:floating].map { replaced[it] || it }.freeze,
      maximized: replaced[prev_state[:maximized]] || prev_state[:maximized],
      focused: replaced[prev_state[:focused]] || prev_state[:focused],
      ratio: prev_state[:ratio]
    )

    # Changes mimi's "focused" value from a window index to a window id. When no window is focused, mimi sends -1.
    focused = raw[:windows][raw[:focused]][:number] unless raw[:focused].negative?

    command = event[:name] if kind == "command"

    # The usable area is the visible area minus reserved space; the content area is that minus the gap at each edge.
    gap = (raw[:gap] || 0).to_f
    visible = Rect.from(raw[:display][:visible])
    usable = visible.inset(options[:top], options[:right], options[:bottom], options[:left])
    content = usable.inset(gap, gap, gap, gap)

    new(event:, kind:, command:, args:, by_id:, focused:, gap:, usable:, content:, was:, base_ratio: options[:ratio])
  end

  # Checks whether a window is open on this display.
  def open?(id) = by_id.key?(id)

  # Reads where a window is on screen.
  def frame_of(id) = Rect.from(by_id[id][:frame])

  # Measures the width main and aux share, the gap between them excluded.
  def inner = content.width - gap

  # Picks a stack's front window: the window about to be focused, else the focused one, else the frontmost.
  #
  # @param stack [Array<Integer>] window ids, such as out.main
  # @param to_focus [Integer, nil] the window about to be focused
  def stack_front(stack, to_focus = nil)
    ([to_focus, focused] & stack).first || stack.min_by { by_id[it][:order] || 0 }
  end

  # Measures one aux window's height, with the gaps between them taken out.
  #
  # @param count [Integer] the number of aux windows
  def aux_height(count) = (content.height - (gap * (count - 1))) / count

  # Finds the aux slot a dragged window aims at.
  #
  # @param top [Numeric] the dragged window's top edge
  # @param count [Integer] the number of aux windows
  def aux_slot(top, count)
    height = aux_height(count)
    # Aim with the center of a slot-sized box at the window's top edge: for an aux window, its own center.
    aim = top + (height / 2)
    # One slot plus the gap below it.
    pitch = height + gap
    ((aim - content.y) / pitch).floor.clamp(0, count - 1)
  end

  # Checks whether a moved or resized window can change the layout: aux needs windows, and nothing is maximized.
  def frame_change_ok?(aux) = !aux.empty? && !open?(was.maximized)

  # Finds a column's narrowest allowed width: MIN_WIDTH, or its widest window minimum if that's wider.
  #
  # @param ids [Array<Integer>] the column's windows, such as out.main
  def min_column_width(ids) = (ids.map { by_id[it].dig(:minSize, :width).to_f } + [MIN_WIDTH]).max
end

# Calculates the new layout for mimi. Commands change this pass's Output and return the window to focus or nil.
module Layout
  module_function

  # Runs one pass over a display's input.
  #
  # @return [Hash{Symbol => Object}] the output hash for mimi
  def run(input)
    # An empty display saves no state, so the next pass starts from the defaults.
    return {frames: [], state: nil} if input.by_id.empty?

    out = reconcile(input)
    focused = input.focused
    # Commands act on the focused window; a floating one takes only togglefloat.
    command = input.command if focused && (!out.floating.include?(focused) || input.command == "togglefloat")
    # Each command returns the window for mimi to focus, or nil.
    out.to_focus =
      case command
      when "stack" then stack(focused, out.main, out.aux)
      when "unstack" then unstack(focused, out.main, out.aux)
      when "swap" then swap(focused, out.main, out.aux, input.stack_front(out.main))
      when "move" then move(focused, out.aux, input.args.first)
      when "stack_next" then stack_step(input, out.main, 1)
      when "stack_prev" then stack_step(input, out.main, -1)
      when "togglefloat" then toggle_float(focused, out)
      when "togglemax" then toggle_max(focused, out)
      when "ratio" then change_ratio(out, input.args.first, input.base_ratio)
      end

    case input.kind
    when "window_move" then out.to_highlight = drag(input, out.main, out.aux)
    when "window_resize" then resize(input, out)
    end

    out.to_focus ||= focus_after_close(input, out.main, out.aux)

    finish(input, out)
  end

  # ===========================================================================
  # STAGE 1: RECONCILE
  # ===========================================================================

  # Brings last pass's state up to date with the open windows: drops closed ones, tiles new ones into aux, refills an
  # emptied main, and keeps the maximized window only while it's tiled and focused.
  def reconcile(input)
    floating = input.was.floating & input.by_id.keys
    tiled = input.by_id.keys - floating
    tiled_focused = input.focused if tiled.include?(input.focused)

    kept_main = input.was.main & tiled
    kept_aux = input.was.aux & tiled

    main =
      if kept_main.empty?
        # An emptied main takes the first aux window.
        [kept_aux.first || tiled_focused || tiled.first].compact
      else
        kept_main
      end

    new_windows = tiled - main - kept_aux
    aux = kept_aux - main + new_windows
    focus_moved = input.kind == "window_focus" && input.focused && input.focused != input.was.maximized
    maximized = input.was.maximized if tiled.include?(input.was.maximized) && !focus_moved

    Output.new(main:, aux:, floating:, ratio: input.was.ratio, maximized:)
  end

  # ===========================================================================
  # STAGE 2: COMMANDS
  # ===========================================================================

  # Moves an aux window to the top of main's stack (`stack`, a drag to main).
  def stack(id, main, aux)
    return unless aux.include?(id)

    aux.delete(id)
    main << id

    nil
  end

  # Moves a window from main to the bottom of aux, as long as main keeps at least one window (`unstack`).
  def unstack(id, main, aux)
    return unless main.include?(id) && main.size > 1

    main.delete(id)
    aux << id

    nil
  end

  # Trades a window with its partner: a main window with the top aux window, or an aux window with main's front (`swap`)
  #
  # @param front [Integer] main's front window, the partner for an aux window
  # @return [Integer, nil] the partner; focus stays in place while the windows trade
  def swap(id, main, aux, front)
    return if aux.empty?

    if main.include?(id)
      partner = aux.first
      main[main.index(id)] = partner
      aux[aux.index(partner)] = id
    else
      partner = front
      aux[aux.index(id)] = partner
      main[main.index(partner)] = id
    end

    partner
  end

  # Moves a window in aux up or down one place, stopping at either end (`move up`, `move down`).
  #
  # @param direction [String] "up" or "down"; anything else does nothing
  def move(id, aux, direction)
    step = {"up" => -1, "down" => 1}[direction]
    return if step.nil?
    return unless aux.include?(id)

    at = aux.index(id)
    to = at + step
    return unless to.between?(0, aux.size - 1)

    aux[at], aux[to] = aux[to], aux[at]

    nil
  end

  # Picks the next or previous window in main's stack, wrapping around at either end (`stack_next`, `stack_prev`).
  #
  # @param step [Integer] 1 for the next window, -1 for the previous
  # @return [Integer, nil] the window for mimi to focus; nil when main has one window
  def stack_step(input, main, step)
    return unless main.size > 1

    at = main.index(input.stack_front(main))
    main[(at + step) % main.size]
  end

  # Floats a tiled window, or tiles a floating one to the bottom of aux (`togglefloat`).
  def toggle_float(id, out)
    if out.floating.include?(id)
      out.floating.delete(id)
      # The only tiled window goes in main.
      if out.main.empty?
        out.main << id
      else
        out.aux << id
      end
    else
      out.main.delete(id)
      out.aux.delete(id)
      out.floating << id
      # An emptied main takes the first aux window.
      out.main << out.aux.shift if out.main.empty? && out.aux.any?
      out.maximized = nil if out.maximized == id
    end

    nil
  end

  # Fills the display with a window, or stops if it already does (`togglemax`).
  def toggle_max(id, out)
    out.maximized = (out.maximized == id) ? nil : id

    nil
  end

  # Widens or narrows main, or returns to the base ratio (`ratio +0.05`, `ratio reset`).
  #
  # @param change [String, nil] "reset", or a signed amount; anything else does nothing
  def change_ratio(out, change, base_ratio)
    return if out.aux.empty?

    if change == "reset"
      out.ratio = base_ratio
    else
      out.ratio += Float(change, exception: false).to_f
    end

    nil
  end

  # Moves dragged tiled windows: aux to main stacks, within aux reorders, main to aux unstacks.
  #
  # @return [Hash, nil] the stack's window for mimi to highlight; a marked aux window would look like a drop onto it
  def drag(input, main, aux)
    return unless input.frame_change_ok?(aux)

    # The first dragged tiled window; floating ones don't tile.
    id = input.event.fetch(:windows, []).find { main.include?(it) || aux.include?(it) }
    return if id.nil?

    # The dividing line between main and aux: the windows sit where last pass's ratio put them.
    boundary = input.content.x + (input.inner * input.was.ratio)
    frame = input.frame_of(id)
    from_aux = aux.include?(id)
    to_main = frame.center.first < boundary
    if from_aux && to_main
      # Aux to main: stack.
      front = input.stack_front(main)
      stack(id, main, aux)
      return {window: front, action: "stack"}
    elsif from_aux
      # Aux to aux: reorder.
      to = input.aux_slot(frame.y, aux.size)
      aux.delete(id)
      aux.insert(to, id)
    elsif !to_main && main.size > 1
      # Main to aux: unstack, keeping main's last window. Aux gains a slot.
      to = input.aux_slot(frame.y, aux.size + 1)
      main.delete(id)
      aux.insert(to, id)
    end

    nil
  end

  # Takes the ratio from a resized window's width.
  def resize(input, out)
    return unless input.frame_change_ok?(out.aux)

    id = input.event.fetch(:windows, []).find { out.main.include?(it) || out.aux.include?(it) }
    return if id.nil?

    # A main window's width is main's share; an aux window's width leaves main the rest.
    share = input.frame_of(id).width / input.inner
    out.ratio = out.aux.include?(id) ? 1 - share : share

    nil
  end

  # Picks a neighbor of last pass's focused window if it closed; nil leaves focus alone.
  #
  # @return [Integer, nil] the window for mimi to focus
  def focus_after_close(input, main, aux)
    gone = input.was.focused
    return if gone.nil? || input.open?(gone)
    # It moved to another display and took focus with it.
    return if input.kind != "window_closed" && input.focused.nil?

    if input.was.aux.include?(gone)
      at = input.was.aux.index(gone)
      # The window below it, else the one above; either may have closed with it.
      below = input.was.aux[at + 1]
      above = input.was.aux[at - 1] if at > 0
      [below, above].find { aux.include?(it) } || input.stack_front(main)
    elsif input.was.main.include?(gone)
      at = input.was.main.index(gone)
      # The window after it in the stack, else main's first: the top of the stack, or the aux window that refilled it.
      after = input.was.main[at + 1]
      main.include?(after) ? after : main.first
    end
  end

  # ===========================================================================
  # STAGE 3: FINISH
  # ===========================================================================

  # Settles the ratio and focus, then builds the output hash for mimi.
  #
  # @return [Hash{Symbol => Object}] the output hash: frames and state, plus focus, stacks, target and unmanaged when set
  def finish(input, out)
    clamp_ratio(input, out)
    out.focused = out.to_focus || input.focused

    output = {
      frames: frames(input, out).map { |id, frame| {number: id, frame: frame.to_points} },
      state: out.to_h.slice(*STATE_FIELDS)
    }
    output[:focus] = out.to_focus if out.to_focus
    output[:stacks] = [{windows: out.main, active: input.stack_front(out.main, out.to_focus)}] if out.main.size > 1
    output[:target] = out.to_highlight if out.to_highlight
    output[:unmanaged] = out.floating.sort if out.floating.any?

    output
  end

  # Clamps the ratio so neither column is narrower than its minimum width.
  def clamp_ratio(input, out)
    return if out.aux.empty?

    low = input.min_column_width(out.main) / input.inner
    high = 1 - (input.min_column_width(out.aux) / input.inner)
    out.ratio =
      if low > high
        (low + high) / 2 # Both minimums don't fit: split the shortfall evenly.
      else
        out.ratio.clamp(low, high)
      end

    nil
  end

  # Places every window: main's stack on the left, aux top to bottom on the right, and a maximized window across the
  # usable area in place of its tiled frame.
  #
  # @return [Hash{Integer => Rect}] each window's frame, by id
  def frames(input, out)
    # The ratio in points: main's share of the width the columns split.
    main_width = (input.inner * out.ratio).round
    main_frame =
      if out.aux.any?
        input.content.with(width: main_width)
      elsif out.main.size == 1
        input.usable # A lone window fills the usable area, with no gap.
      else
        input.content
      end

    frames = out.main.to_h { [it, main_frame] }
    out.aux.each_with_index do |id, at|
      height = input.aux_height(out.aux.size)
      y = input.content.y + (at * (height + input.gap))
      frames[id] = Rect.new(x: input.content.x + main_width + input.gap, y:, width: input.inner - main_width, height:)
    end

    # It stays in front because it has focus; reconcile clears maximized when focus moves.
    frames[out.maximized] = input.usable if out.maximized

    frames
  end
end

# Runs the layout: per input line from mimi, or once from a terminal.
module Runner
  module_function

  # Parses the command line's name=value pairs over the defaults.
  #
  # @param args [Array<String>] the script arguments, such as "ratio=0.6"
  # @return [Hash{Symbol => Float}] DEFAULTS with the given values replaced
  # @raise [ArgumentError] when a name is unknown or has no value
  def parse(args)
    options = DEFAULTS.dup
    args.each do |arg|
      name, value = arg.split("=", 2)
      key = name.to_sym
      raise ArgumentError, "unknown argument: #{arg}" unless DEFAULTS.key?(key) && value

      options[key] = Float(value)
    end

    options
  end

  # Runs a pass per input line until stdin closes. mimi starts the script this way, in either layout_mode: one JSON
  # object per line, one display each, and one object back per line.
  #
  # @param options [Hash{Symbol => Float}] the script arguments, as parse returns them
  def serve(options)
    # JSON is UTF-8 even when there's no locale, as under launchd.
    $stdin.set_encoding(Encoding::UTF_8)
    $stdin.each_line do |line|
      next if line.strip.empty?

      raw = JSON.parse(line, symbolize_names: true, freeze: true)
      output = Layout.run(Input.from(raw, options))
      $stdout.puts(JSON.generate(output))
      # A pipe holds output back until its buffer fills; mimi waits for each line.
      $stdout.flush
    end
  end

  # Lays out every display once and applies the frames. A terminal starts the script this way: `mimi tiling preview
  # --input` returns one input per display, as an array.
  #
  # @param options [Hash{Symbol => Float}] the script arguments, as parse returns them
  def apply_once(options)
    inputs = JSON.parse(mimi("tiling", "preview", "--input"), symbolize_names: true, freeze: true)
    frames = inputs.flat_map do |raw|
      Layout.run(Input.from(raw, options))[:frames]
    end
    mimi("action", "apply_frames", stdin: JSON.generate(frames)) unless frames.empty?
  end

  # Runs mimi with the given arguments.
  #
  # @return [String] what mimi printed
  # @raise [RuntimeError] when mimi exits with an error
  def mimi(*args, stdin: "")
    stdout, status = Open3.capture2("mimi", *args, stdin_data: stdin)
    raise "mimi #{args.join(" ")} failed" unless status.success?

    stdout.force_encoding(Encoding::UTF_8)
  end
end

if $PROGRAM_NAME == __FILE__
  options = Runner.parse(ARGV)
  if $stdin.tty?
    Runner.apply_once(options)
  else
    Runner.serve(options)
  end
end
