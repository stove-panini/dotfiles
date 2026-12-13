#!/usr/bin/env ruby
# frozen_string_literal: true

# A mimi tiling layout: one main window on the left, and aux on the right as a column or a deck of cards. The deck
# needs [tiling.stackbar]. Setup, features and the mouse actions are in README-main-aux.md.
#
# Usage: main-aux.rb [ratio=0.5] [top=0] [right=0] [bottom=0] [left=0]
# Commands: stack_next, stack_prev, swap, move up|down, ratio +0.05|-0.05|reset, togglefloat, toggledeck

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
STATE_FIELDS = %i[main aux floating focused ratio deck].freeze

# Last pass's state, read-only.
#
# @attr_reader main [Integer, nil] the main window; nil when every window floats
# @attr_reader aux [Array<Integer>] window ids in the aux column, top to bottom
# @attr_reader floating [Array<Integer>] window ids left untiled
# @attr_reader focused [Integer, nil] the focused window
# @attr_reader ratio [Float] main's share of the width
# @attr_reader deck [Boolean] whether aux is drawn as a deck of cards instead of a column
State = Data.define(*STATE_FIELDS)

# This pass's state, built up as the pass runs. Its first fields are STATE_FIELDS, as documented on State; the last
# three are for mimi.
#
# @attr to_focus [Integer, nil] a window for mimi to focus; nil leaves focus alone
# @attr to_highlight [Hash, nil] the window a dragged swap trades with, for mimi to highlight, sent as target:
#   {window: id, action: "swap"}
# @attr to_raise [Integer, nil] the deck card a flip focuses, sent as the stack's active; nil keeps the active card
Output = Struct.new(*STATE_FIELDS, :to_focus, :to_highlight, :to_raise)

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
Input = Data.define(:event, :kind, :command, :args, :by_id, :focused, :gap, :usable, :content, :was, :base_ratio) do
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
    prev_state = raw[:state] || {main: nil, aux: [], floating: [], ratio: options[:ratio]}
    was = State.new(
      main: replaced[prev_state[:main]] || prev_state[:main],
      aux: prev_state[:aux].map { replaced[it] || it }.freeze,
      floating: prev_state[:floating].map { replaced[it] || it }.freeze,
      focused: replaced[prev_state[:focused]] || prev_state[:focused],
      ratio: prev_state[:ratio],
      # A missing key means a column.
      deck: prev_state.fetch(:deck, false)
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

  # Picks a stack's active card: its frontmost window.
  #
  # @param stack [Array<Integer>] window ids, such as out.aux
  def active_card(stack) = stack.min_by { by_id[it][:order] || 0 }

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

  # Checks whether a moved or resized window can change the layout: aux needs windows.
  def frame_change_ok?(aux) = !aux.empty?

  # Finds a column's narrowest allowed width: MIN_WIDTH, or its widest window minimum if that's wider.
  #
  # @param ids [Array<Integer>] the column's windows, such as out.aux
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
      when "swap" then swap(input, focused, out)
      when "move" then move(focused, out.aux, input.args.first)
      when "stack_next" then stack_step(input, out, 1)
      when "stack_prev" then stack_step(input, out, -1)
      when "togglefloat" then toggle_float(focused, out)
      when "ratio" then change_ratio(out, input.args.first, input.base_ratio)
      when "toggledeck" then toggle_deck(out)
      end

    case input.kind
    when "window_move" then out.to_highlight = drag(input, out)
    when "window_resize" then resize(input, out)
    end

    out.to_focus ||= focus_after_close(input, out.main, out.aux)

    finish(input, out)
  end

  # ===========================================================================
  # STAGE 1: RECONCILE
  # ===========================================================================

  # Brings last pass's state up to date with the open windows: drops closed ones, tiles new ones into aux, refills an
  # emptied main.
  def reconcile(input)
    floating = input.was.floating & input.by_id.keys
    tiled = input.by_id.keys - floating
    tiled_focused = input.focused if tiled.include?(input.focused)

    kept_aux = input.was.aux & tiled
    # An emptied main takes the first aux window.
    main = tiled.include?(input.was.main) ? input.was.main : kept_aux.first || tiled_focused || tiled.first

    new_windows = tiled - [main] - kept_aux
    aux = kept_aux - [main] + new_windows

    Output.new(main:, aux:, floating:, ratio: input.was.ratio, deck: input.was.deck)
  end

  # ===========================================================================
  # STAGE 2: COMMANDS
  # ===========================================================================

  # Trades a window with its partner: main with the top aux window or the deck's active card, or an aux window with
  # main (`swap`).
  #
  # @return [Integer, nil] the partner; focus stays in place while the windows trade
  def swap(input, id, out)
    return if out.aux.empty?

    if out.main == id
      partner = out.deck ? input.active_card(out.aux) : out.aux.first
      out.aux[out.aux.index(partner)] = id
      out.main = partner
    else
      partner = out.main
      out.aux[out.aux.index(id)] = partner
      out.main = id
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

  # Picks the next or previous card in aux's deck, wrapping around at either end (`stack_next`, `stack_prev`).
  #
  # @param step [Integer] 1 for the next card, -1 for the previous
  # @return [Integer, nil] the card for mimi to focus; nil outside a deck of two or more
  def stack_step(input, out, step)
    return unless out.deck && out.aux.size > 1

    at = out.aux.index(input.active_card(out.aux))
    out.to_raise = out.aux[(at + step) % out.aux.size]
  end

  # Floats a tiled window, or tiles a floating one to the bottom of aux (`togglefloat`).
  #
  # @return [Integer] the toggled window; focusing it keeps it in front of the retiled windows
  def toggle_float(id, out)
    if out.floating.include?(id)
      out.floating.delete(id)
      # The only tiled window goes in main.
      if out.main.nil?
        out.main = id
      else
        out.aux << id
      end
    else
      out.aux.delete(id)
      out.floating << id
      # An emptied main takes the first aux window.
      out.main = out.aux.shift if out.main == id
    end

    id
  end

  # Shows aux as a deck of cards, or as a column again (`toggledeck`).
  def toggle_deck(out)
    out.deck = !out.deck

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

  # Moves a dragged tiled window: aux to main or main to aux swaps, within aux's column reorders.
  #
  # @return [Hash, nil] the window a swap trades with, for mimi to highlight; a reorder marks none
  def drag(input, out)
    return unless input.frame_change_ok?(out.aux)

    # The first dragged tiled window; floating ones don't tile.
    id = input.event.fetch(:windows, []).find { out.main == it || out.aux.include?(it) }
    return if id.nil?

    # The dividing line between main and aux: the windows sit where last pass's ratio put them.
    boundary = input.content.x + (input.inner * input.was.ratio)
    frame = input.frame_of(id)
    from_aux = out.aux.include?(id)
    to_main = frame.center.first < boundary
    # Main held over main, or a card dropped back on its deck.
    return if !from_aux && to_main
    return if from_aux && !to_main && out.deck

    if from_aux && !to_main
      # Aux to aux: reorder. Marks none: a marked aux window would look like a swap with it.
      to = input.aux_slot(frame.y, out.aux.size)
      out.aux.delete(id)
      out.aux.insert(to, id)
      partner = nil
    elsif from_aux
      # Aux to main: trade with main.
      partner = swap(input, id, out)
    else
      # Main to aux: trade with the aimed slot's window, or the deck's active card.
      partner = out.deck ? input.active_card(out.aux) : out.aux[input.aux_slot(frame.y, out.aux.size)]
      swap(input, partner, out)
    end

    {window: partner, action: "swap"} if partner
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
    was_focused = input.was.focused
    return if was_focused.nil? || input.open?(was_focused)
    # It moved to another display and took focus with it.
    return if input.kind != "window_closed" && input.focused.nil?

    if input.was.deck && input.was.aux.include?(was_focused)
      # The deck's new active card; main once the deck is empty.
      input.active_card(aux) || main
    elsif input.was.aux.include?(was_focused)
      at = input.was.aux.index(was_focused)
      # The window below it, else the one above; either may have closed with it.
      below = input.was.aux[at + 1]
      above = input.was.aux[at - 1] if at > 0
      [below, above].find { aux.include?(it) } || main
    elsif input.was.main == was_focused
      # The window that refilled main.
      main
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
    output[:stacks] = [{windows: out.aux, active: out.to_raise || input.active_card(out.aux)}] if out.deck && out.aux.size > 1
    output[:target] = out.to_highlight if out.to_highlight
    output[:unmanaged] = out.floating.sort if out.floating.any?

    output
  end

  # Clamps the ratio so neither column is narrower than its minimum width.
  def clamp_ratio(input, out)
    return if out.aux.empty?

    low = input.min_column_width([out.main]) / input.inner
    high = 1 - (input.min_column_width(out.aux) / input.inner)
    out.ratio =
      if low > high
        (low + high) / 2 # Both minimums don't fit: split the shortfall evenly.
      else
        out.ratio.clamp(low, high)
      end

    nil
  end

  # Places every window: main on the left, aux top to bottom on the right.
  #
  # @return [Hash{Integer => Rect}] each window's frame, by id
  def frames(input, out)
    return {} if out.main.nil?

    # The ratio in points: main's share of the width the columns split.
    main_width = (input.inner * out.ratio).round
    # A lone window fills the usable area, with no gap.
    main_frame = out.aux.any? ? input.content.with(width: main_width) : input.usable

    frames = {out.main => main_frame}
    # The aux column; each deck card fills it.
    aux_column = input.content.with(x: input.content.x + main_width + input.gap, width: input.inner - main_width)
    out.aux.each_with_index do |id, at|
      height = input.aux_height(out.aux.size)
      y = input.content.y + (at * (height + input.gap))
      frames[id] = out.deck ? aux_column : aux_column.with(y:, height:)
    end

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
