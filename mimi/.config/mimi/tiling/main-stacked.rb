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
Frame = Data.define(:x, :y, :width, :height) do
  # Builds a frame from a hash as mimi sends it.
  #
  # @param raw [Hash{Symbol => Numeric}] a frame from mimi's JSON; keys other than x, y, width and height are ignored
  def self.from(raw) = new(**raw.slice(*members))

  # Shrinks the frame by the given points at each edge.
  def inset(top, right, bottom, left)
    with(x: x + left, y: y + top, width: width - left - right, height: height - top - bottom)
  end

  # Finds the frame's center, as [x, y].
  def center = [x + (width / 2.0), y + (height / 2.0)]

  # Rounds the frame to whole points for the layout output.
  #
  # @return [Hash{Symbol => Integer}] x, y, width and height
  def to_points = to_h.transform_values(&:round)
end

# The fields State and Output share: the layout's memory between passes, saved in the output's state.
STATE_FIELDS = %i[main aux floating ratio focused maximized].freeze

# Last pass's state, read-only.
#
# @attr_reader main [Array<Integer>] window ids in main's stack, in stack order
# @attr_reader aux [Array<Integer>] window ids in the aux column, top to bottom
# @attr_reader floating [Array<Integer>] window ids left untiled
# @attr_reader ratio [Float] main's share of the width
# @attr_reader focused [Integer, nil] the focused window
# @attr_reader maximized [Integer, nil] the window filling the display
State = Data.define(*STATE_FIELDS)

# This pass's state, built up as the pass runs. Its first fields are STATE_FIELDS, as documented on State; the last two
# are for mimi.
#
# @attr focus [Integer, nil] a window to focus now; nil leaves focus alone
# @attr target [Hash, nil] during a drag, the window to highlight as the drop location:
#   {window: id, action: "stack"|"swap"|"insert"}
Output = Struct.new(*STATE_FIELDS, :focus, :target)

# One display's input, read-only all the way down.
#
# @attr_reader event [Hash{Symbol => Object}] the event or command, as mimi sent it
# @attr_reader kind [String] the event's kind, such as "command" or "window_focus"
# @attr_reader command [String, nil] the command's name; nil unless it's a command the focused window can take
# @attr_reader args [Array] the command's arguments
# @attr_reader by_id [Hash{Integer => Hash}] the open windows, keyed by window id
# @attr_reader focused [Integer, nil] the focused window
# @attr_reader gap [Float] points between windows, and around them at the usable area's edges
# @attr_reader usable [Frame] the display's visible area minus the reserved edges
# @attr_reader content [Frame] the usable area minus the gap at each edge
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
      ratio: prev_state[:ratio],
      focused: replaced[prev_state[:focused]] || prev_state[:focused],
      maximized: replaced[prev_state[:maximized]] || prev_state[:maximized]
    )

    # Changes mimi's "focused" value from a window index to a window id. When no window is focused, mimi sends -1.
    focused = raw[:windows][raw[:focused]][:number] unless raw[:focused].negative?

    # Ensure that an incoming command can actually take effect.
    command_name = event[:name] if kind == "command"
    command =
      if focused.nil?
        nil # Commands only act on a focused window.
      elsif was.floating.include?(focused) && command_name != "togglefloat"
        nil # A floating window only takes togglefloat.
      else
        command_name
      end

    # The usable area is the visible area minus reserved space; the content area is that minus the gap at each edge.
    gap = (raw[:gap] || 0).to_f
    visible = Frame.from(raw[:display][:visible])
    usable = visible.inset(options[:top], options[:right], options[:bottom], options[:left])
    content = usable.inset(gap, gap, gap, gap)

    new(event:, kind:, command:, args:, by_id:, focused:, gap:, usable:, content:, was:, base_ratio: options[:ratio])
  end

  # Checks whether a window is open on this display.
  def open?(id) = by_id.key?(id)
end

# Calculates the new layout for mimi. Every method takes one display's Input as `input`; commands also take this pass's
# Output as `out`, and change it.
module Layout
  module_function

  # Runs one pass over a display's input.
  #
  # @return [Hash{Symbol => Object}] the output hash for mimi
  def run(input)
    return {frames: [], state: nil} if input.by_id.empty?

    reconcile(input)
  end

  # ===========================================================================
  # STAGE 1: RECONCILE
  # ===========================================================================

  # Starts this pass's state from last pass's, dropping closed windows. An emptied main takes the first aux window; new
  # windows join aux.
  def reconcile(input)
    floating = input.was.floating.select { input.open?(it) }
    if input.command == "togglefloat"
      floating = floating.include?(input.focused) ? floating - [input.focused] : floating + [input.focused]
    end
    ids = input.by_id.keys - floating
    main = input.was.main & ids
    aux = input.was.aux & ids
    focused = input.focused unless floating.include?(input.focused)
    main = [aux.first || focused || ids.first].compact if main.empty?
    aux -= main
    new = ids - main - aux

    Output.new(main:, aux: aux + new, floating:, ratio: input.was.ratio,
      maximized: kept_maximized(input, ids))
  end

  # Keeps last pass's maximized window unless it closed, floats, or lost focus.
  #
  # @param tiled [Array<Integer>] this pass's tiled window ids
  # @return [Integer, nil] the window to keep maximized
  def kept_maximized(input, tiled)
    current = input.was.maximized
    return unless tiled.include?(current)
    # Focus moved to another window here.
    return if input.kind == "window_focus" && input.focused && input.focused != current

    current
  end
end

###############################################################################
###############################################################################
###############################################################################
###############################################################################
#### BEGIN: TO BE REPLACED
####
PassState = Struct.new(:main, :aux, :floating, :ratio, :focused, :maximized)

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
    @command = @event[:name] if @kind == "command"
    @args = @event.fetch(:args, [])

    # The open windows and focus
    @by_id = input[:windows].to_h { [it[:number], it] }
    @focused = input[:windows][input[:focused]][:number] unless input[:focused].negative?

    # Last pass's state
    state = input[:state] || {}
    # Native tabs are windows of their own with their own window IDs. When an
    # active tab changes, mimi reports the old window ID as "replaced".
    @selected_tab_changes = input.fetch(:replaced, []).to_h { [it[:was], it[:window]] }
    @was = PassState.new(
      main: state.fetch(:main, []).map { selected_tab_id(it) },
      aux: state.fetch(:aux, []).map { selected_tab_id(it) },
      floating: state.fetch(:floating, []).map { selected_tab_id(it) },
      ratio: state.fetch(:ratio, base_ratio),
      focused: selected_tab_id(state[:focused]),
      maximized: selected_tab_id(state[:maximized])
    ).freeze

    # Commands on the focused window; a floating one takes only togglefloat
    floats = @was.floating.include?(@focused)
    @focused_command = @command if @focused && (!floats || @command == "togglefloat")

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
    return {frames: [], state: nil} if @by_id.empty?

    @next = reconcile
    # `togglefloat` acts in reconcile, since it changes which windows tile
    case @focused_command
    when "stack" then stack(@focused)
    when "unstack" then unstack
    when "swap" then focus = swap(@focused)
    when "move" then move
    when "stack_next" then focus = stack_step(1)
    when "stack_prev" then focus = stack_step(-1)
    when "togglemax" then toggle_max
    end
    change_ratio if @command == "ratio"
    target = drag if @kind == "window_move"
    resize if @kind == "window_resize"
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
    if @focused_command == "togglefloat"
      floating = floating.include?(@focused) ? floating - [@focused] : floating + [@focused]
    end
    ids = @by_id.keys - floating
    main = @was.main & ids
    aux = @was.aux & ids
    focused = @focused unless floating.include?(@focused)
    main = [aux.first || focused || ids.first].compact if main.empty?
    aux -= main
    new = ids - main - aux
    PassState.new(main:, aux: aux + new, floating:, ratio: @was.ratio,
      maximized: kept_maximized(ids))
  end

  # Keep last pass's maximized window unless it closed, floats, or lost focus
  def kept_maximized(tiled)
    current = @was.maximized
    return unless tiled.include?(current)
    # Focus moved to another window here
    return if @kind == "window_focus" && @focused && @focused != current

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
    to = at + {"up" => -1, "down" => 1}.fetch(@args.first, 0)
    @next.aux[at], @next.aux[to] = @next.aux[to], @next.aux[at] if to.between?(0, @next.aux.size - 1)
  end

  # Fill the display with the focused window, or stop if it does (`togglemax`)
  def toggle_max
    @next.maximized = (@was.maximized == @focused) ? nil : @focused
  end

  # Widen or narrow main, or return to the base ratio (`ratio`)
  def change_ratio
    return if @next.aux.empty?

    if @args.first == "reset"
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
      (center_x < boundary) ? drag_to_main(id) : drag_to_aux(id, center_y)
    end.last
  end

  # Swap a window dragged to main if shift is held, else stack; returns target
  def drag_to_main(id)
    out = stack_front(@next.main)
    if @event.fetch(:modifiers, []).include?("shift")
      swap(id)
      {window: out, action: "swap"}
    else
      stack(id)
      {window: out, action: "stack"}
    end
  end

  # Move a window dragged within aux to its slot; nil if it didn't move
  def drag_to_aux(id, center_y)
    # The slot the center is in, counting the gap below a slot as part of it
    at = ((center_y - @content.y) / (aux_height + @gap)).floor.clamp(0, @next.aux.size - 1)
    return if @next.aux[at] == id

    target = {window: @next.aux[at], action: "insert"}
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
    return if @kind != "window_closed" && @focused.nil?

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
      frames: frames.map { |id, frame| {number: id, frame: frame.to_points} },
      state: @next.to_h
    }
    output[:focus] = focus if focus
    output[:stacks] = [{windows: @next.main.dup, active: stack_front(@next.main, focus)}] if @next.main.size > 1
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
####
#### END: TO BE REPLACED
###############################################################################
###############################################################################
###############################################################################
###############################################################################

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

  # Runs a pass per input line until stdin closes, or once from a terminal.
  #
  # @yieldparam raw [Hash{Symbol => Object}] one display's parsed input
  # @yieldreturn [Hash{Symbol => Object}] the output hash for mimi
  def serve(&pass)
    return run_once(pass) if $stdin.tty?

    # JSON is UTF-8 even when there's no locale, as under launchd.
    $stdin.set_encoding(Encoding::UTF_8)
    $stdin.each_line do |line|
      next if line.strip.empty?

      $stdout.puts(JSON.generate(pass.call(JSON.parse(line, symbolize_names: true))))
      $stdout.flush
    end
  end

  # Lays out the desktop once from mimi's preview inputs and applies the frames.
  #
  # @param pass [Proc] builds the output hash from one display's parsed input
  def run_once(pass)
    inputs = JSON.parse(mimi("tiling", "preview", "--input"), symbolize_names: true)
    frames = inputs.flat_map { pass.call(it)[:frames] }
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
  Runner.serve { Pass.new(it, options[:ratio], options).call } # temp
end
