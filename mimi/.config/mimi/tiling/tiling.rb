# frozen_string_literal: true

require 'json'
require 'open3'

# Toolkit for the Ruby layouts, from mimi's rules.py. A layout reads JSON input
# objects on stdin and prints one output object for each on stdout; see
# docs/TILING.md and docs/LAYOUT_CONTRACT.md in mimi. Inputs are parsed with
# symbol keys: input[:windows], window[:frame][:x].
module Tiling
  # A rectangle in points: a window's frame or an area of a display.
  Frame = Data.define(:x, :y, :width, :height) do
    # Build a frame from a hash as mimi sends it.
    def self.from(hash) = new(**hash.slice(*members))

    # Shrink the frame by the given points at each edge.
    def inset(top:, right:, bottom:, left:)
      with(x: x + left, y: y + top, width: width - left - right, height: height - top - bottom)
    end

    # Find the frame's center, as [x, y].
    def center = [x + (width / 2.0), y + (height / 2.0)]

    # Round the frame to whole points, as a hash for the layout output.
    def to_points = to_h.transform_values(&:round)
  end

  # Points kept clear at each display edge, inside the gap: DEFAULT, or what a
  # `padding` command put in state.
  module Padding
    module_function

    # A number pads every display; a hash from display index to a number pads
    # those displays only: right: { 2 => 320 }.
    DEFAULT = { top: 0, bottom: 0, left: 0, right: 0 }.freeze
    SIDES = DEFAULT.keys.freeze

    # Look up the padding at one edge of the input's display, preferring a
    # `padding` override in state.
    # input: the layout input, for the display index
    # side: the edge, as a symbol
    # state: the layout state
    def at(input, side, state)
      override = state&.dig(:padding) || {}
      return 0.0 if override[:off]

      points = override.fetch(side, DEFAULT[side])
      points = points.fetch(input[:display][:index], 0) if points.is_a?(Hash)
      points.to_f
    end

    # Apply a `padding` command to state: `off`, `on`, `reset`, or `<side> <points>`.
    # args: the command's arguments, or nil when the event is not one
    # state: the layout state, changed in place
    def apply_command(args, state)
      return if args.nil? || args.empty?

      override = (state[:padding] ||= {})
      case args
      in ['reset', *] then override.clear
      in ['on' | 'off' => word, *] then override[:off] = word == 'off'
      in [side, points] if SIDES.include?(side.to_sym)
        value = Float(points, exception: false)
        override[side.to_sym] = value if value
      else nil
      end
    end
  end

  # Runs a layout: once per input object from mimi, or once against the desktop
  # when started from a terminal.
  module Runner
    module_function

    # Run the layout on every input object until stdin closes. Each one arrives
    # on its own line. With a terminal on stdin, lay out the desktop once
    # instead and apply it.
    def serve(&layout)
      return run_once(layout) if $stdin.tty?

      # JSON is UTF-8 even when there's no locale, as under launchd.
      $stdin.set_encoding(Encoding::UTF_8)
      $stdin.each_line do |line|
        next if line.strip.empty?

        $stdout.puts(JSON.generate(layout.call(JSON.parse(line, symbolize_names: true))))
        $stdout.flush
      end
    end

    # Lay the desktop out once on the inputs the daemon would send, one per
    # display, then apply every frame together. State starts empty.
    def run_once(layout)
      inputs = JSON.parse(mimi('tiling', 'preview', '--input'), symbolize_names: true)
      frames = inputs.flat_map { layout.call(it)[:frames] }
      mimi('action', 'apply_frames', stdin: JSON.generate(frames)) unless frames.empty?
    end

    # Run mimi, raising if it fails; returns what it printed.
    def mimi(*args, stdin: '')
      stdout, status = Open3.capture2('mimi', *args, stdin_data: stdin)
      raise "mimi #{args.join(' ')} failed" unless status.success?

      stdout.force_encoding(Encoding::UTF_8)
    end
  end

  module_function

  # Run a layout with Runner: once per input object from mimi, or once against
  # the desktop from a terminal.
  def serve(&) = Runner.serve(&)

  # Read the gap mimi resolved for between windows and at the display's edges.
  def gap(input) = (input[:gap] || 0).to_f

  # Inset the display's visible frame by gap and padding, after applying any
  # `padding` command to state.
  def area(input, gap, state = nil)
    Padding.apply_command(command(input, 'padding'), state) if state
    edges = Padding::SIDES.to_h { [it, gap + Padding.at(input, it, state)] }
    Frame.from(input[:display][:visible]).inset(**edges)
  end

  # Look up the focused window's number; nil when focus is off this display.
  def focused_number(input)
    input[:windows][input[:focused]][:number] unless input[:focused].negative?
  end

  # Pick the window of a stack being seen: the one about to be focused, else
  # the focused one, else the frontmost on screen.
  # input: the layout input, for focus and window order
  # windows: the stack's window numbers
  # focus: the window this pass will focus, if any
  def shown(input, windows, focus = nil)
    return focus if windows.include?(focus)

    focused = focused_number(input)
    return focused if windows.include?(focused)

    order = input[:windows].to_h { [it[:number], it[:order] || 0] }
    windows.min_by { order.fetch(it, 1 << 30) }
  end

  # List the modifier keys held during a drag.
  def modifiers(input) = input[:event].fetch(:modifiers, [])

  # List the windows mimi should leave alone: state's floating list when the
  # layout keeps one, else the list mimi echoed back.
  def unmanaged_of(input, state = nil)
    (state&.key?(:floating) ? state[:floating] : input.fetch(:unmanaged, [])).sort
  end

  # Map each window that took another's place, such as a native tab brought to
  # the front, from the old number to the new.
  def replaced(input) = input.fetch(:replaced, []).to_h { [it[:was], it[:window]] }

  # Build the layout output, with frames in whole points. Each extra (focus,
  # unmanaged, stacks, target) is left out when nil or empty.
  def output(frames, state, **extra)
    {
      frames: frames.map { |number, frame| { number:, frame: frame.to_points } },
      state:,
      **extra.reject { |_, value| value.nil? || value == [] }
    }
  end

  # Apply a temporary maximize (`togglemax`) over the layout's frames, keeping
  # its one fact in state[:maximized]. It ends on the command again, when the
  # window goes away, or when focus moves to another tiled window.
  # input: the layout input
  # state: the layout state, changed in place
  # frames: [number, Frame] pairs from the layout
  # area: the frame a maximized window fills
  def maximized(input, state, frames, area)
    numbers = frames.map(&:first)
    current = replaced(input).fetch(state[:maximized], state[:maximized])
    focused = focused_number(input)
    if command(input, 'togglemax') && numbers.include?(focused)
      current = current == focused ? nil : focused
    elsif !numbers.include?(current) || focus_left?(input, current, numbers)
      current = nil
    end

    state[:maximized] = current
    return frames if current.nil?

    frames.map { |number, frame| [number, number == current ? area : frame] }
  end

  # Check whether this pass is focus moving to a tiled window other than this one.
  # input: the layout input
  # number: the window focus may have left
  # tiled: the tiled windows' numbers
  def focus_left?(input, number, tiled)
    focused = focused_number(input)
    input[:event][:kind] == 'window_focus' && tiled.include?(focused) && focused != number
  end

  # Get the command's arguments when the event is that command; nil otherwise.
  def command(input, name)
    event = input[:event]
    event.fetch(:args, []) if event[:kind] == 'command' && event[:name] == name
  end

  # Map each window mimi has seen refuse a smaller size to its [width, height]
  # minimum; 0 on an axis it took as asked.
  def min_sizes(input)
    input[:windows].select { it[:minSize] }.to_h do |window|
      size = window[:minSize]
      [window[:number], [size.fetch(:width, 0).to_f, size.fetch(:height, 0).to_f]]
    end
  end

  # Raise each size to its minimum, taking the extra from the rest in
  # proportion to what they have to spare.
  # sizes: the sizes wanted
  # mins: each size's minimum
  def fit(sizes, mins)
    short = sizes.zip(mins).map { |size, min| [min - size, 0.0].max }
    spare = sizes.zip(mins, short).map { |size, min, lack| lack.positive? ? 0.0 : [size - min, 0.0].max }
    total = spare.sum
    take = [short.sum, total].min
    sizes.zip(short, spare).map { |size, lack, give| size + lack - (total.positive? ? take * give / total : 0) }
  end
end
