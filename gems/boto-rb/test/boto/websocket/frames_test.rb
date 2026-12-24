# frozen_string_literal: true

require "test_helper"
require "async"
require "protocol/websocket"
require "stringio"

module Boto
  module WebSocket
    class FramesTest < Minitest::Test
      PROTOCOL = ::Protocol::WebSocket
      MASK = "\x01\x02\x03\x04".b
      PER_SECOND = 2
      SERVER_TEXT_OK = [0x81, 0x02, "o".ord, "i".ord].freeze
      CLOSE_1000 = [0x88, 0x02, 0x03, 0xE8].freeze
      NO_WAIT = ->(seconds) { raise "unexpected wait of #{seconds}s" }.freeze

      # Duplex IO: serves the client bytes and keeps what the server wrote.
      class FakeIO
        attr_reader :input, :written

        def initialize(input = "".b)
          @input = StringIO.new(input)
          @written = String.new(encoding: Encoding::BINARY)
        end

        def read(length = nil) = @input.read(length)

        def write(bytes)
          Fiber.scheduler&.kernel_sleep(0)
          @written << bytes
          bytes.bytesize
        end

        def flush = self
      end

      def test_reads_a_masked_text_message
        frames = build(FakeIO.new(client(PROTOCOL::TextFrame, "hello")))

        message = frames.read

        assert_equal "hello", message
        assert_equal Encoding::UTF_8, message.encoding
        assert_nil frames.read
      end

      def test_writes_a_server_text_frame_without_mask
        io = FakeIO.new
        build(io).write("oi")

        assert_equal SERVER_TEXT_OK, io.written.bytes
      end

      def test_answers_ping_with_pong_carrying_the_same_payload
        io = FakeIO.new(client(PROTOCOL::PingFrame, "abc") + client(PROTOCOL::TextFrame, "next"))

        assert_equal "next", build(io).read
        assert_equal [0x8A, 0x03, *"abc".bytes], io.written.bytes
      end

      def test_ignores_pong
        io = FakeIO.new(client(PROTOCOL::PongFrame, "x") + client(PROTOCOL::TextFrame, "next"))

        assert_equal "next", build(io).read
        assert_empty io.written
      end

      def test_client_close_is_answered_once_and_ends_the_read
        close = close_bytes([1000, ""].pack("na*"))
        io = FakeIO.new(close + client(PROTOCOL::TextFrame, "after"))
        frames = build(io)

        assert_nil frames.read
        assert_predicate frames, :closed?
        assert_equal CLOSE_1000, io.written.bytes
        assert_equal close.bytesize, io.input.pos
      end

      def test_malformed_close_body_ends_the_read_without_error
        io = FakeIO.new(close_bytes("\x01".b))

        assert_nil build(io).read
        assert_equal CLOSE_1000, io.written.bytes
      end

      def test_end_of_input_returns_nil
        assert_nil build(FakeIO.new).read
      end

      def test_close_twice_writes_one_frame
        io = FakeIO.new
        frames = build(io)

        frames.close(1000)
        frames.close(1001)

        assert_equal CLOSE_1000, io.written.bytes
      end

      def test_writes_return_false_after_close
        io = FakeIO.new
        frames = build(io)
        frames.close(1000)
        written = io.written.bytesize

        refute frames.write("late")
        refute frames.ping
        assert_equal written, io.written.bytesize
      end

      def test_read_after_close_does_not_touch_the_io
        io = FakeIO.new(client(PROTOCOL::TextFrame, "never"))
        frames = build(io)
        frames.close(1000)

        assert_nil frames.read
        assert_equal 0, io.input.pos
      end

      def test_close_swallows_io_errors_and_marks_closed
        [Errno::EPIPE, ::Protocol::HTTP::RemoteError].each do |error|
          io = FakeIO.new
          io.define_singleton_method(:write) { |_bytes| raise error }
          frames = build(io)

          frames.close(1000)

          assert_predicate frames, :closed?
        end
      end

      def test_ping_writes_an_empty_unmasked_ping
        io = FakeIO.new

        assert build(io).ping
        assert_equal [0x89, 0x00], io.written.bytes
      end

      def test_unmasked_client_frame_is_protocol_error
        assert_violation 1002, client(PROTOCOL::TextFrame, "x", mask: false)
      end

      def test_unmasked_control_frame_is_protocol_error
        assert_violation 1002, client(PROTOCOL::PingFrame, "", mask: false)
      end

      def test_reserved_flags_is_protocol_error
        assert_violation 1002, client(PROTOCOL::TextFrame, "x", flags: 0b100)
      end

      def test_reserved_opcode_is_protocol_error
        assert_violation 1002, "\x83\x80\x00\x00\x00\x00".b
      end

      def test_control_frame_longer_than_125_is_protocol_error
        assert_violation 1002, client(PROTOCOL::PingFrame, "x" * 126)
      end

      def test_binary_message_is_unsupported_data
        assert_violation 1003, client(PROTOCOL::BinaryFrame, "x")
      end

      def test_continuation_without_a_message_is_protocol_error
        assert_violation 1002, client(PROTOCOL::ContinuationFrame, "x")
      end

      def test_new_text_inside_fragments_is_protocol_error
        bytes = client(PROTOCOL::TextFrame, "ab", finished: false) + client(PROTOCOL::TextFrame, "cd")

        assert_violation 1002, bytes
      end

      def test_invalid_utf8_is_invalid_payload
        assert_violation 1007, client(PROTOCOL::TextFrame, "\xff".b)
      end

      def test_fragments_are_joined
        bytes = fragments(%w[ab cd ef])

        assert_equal "abcdef", build(FakeIO.new(bytes)).read
      end

      def test_fragments_over_the_limit_is_message_too_big
        assert_violation 1009, fragments(%w[abc de]), max_message_size: 4
      end

      def test_single_message_over_the_limit_is_message_too_big
        assert_violation 1009, client(PROTOCOL::TextFrame, "abcd"), max_message_size: 3
      end

      def test_message_at_the_limit_passes
        frames = build(FakeIO.new(client(PROTOCOL::TextFrame, "abc")), max_message_size: 3)

        assert_equal "abc", frames.read
      end

      def test_frame_announcing_two_to_the_forty_is_refused_without_reading_the_body
        header = "\x81\xFF".b + [2**40].pack("Q>") + MASK
        io = FakeIO.new(header)

        error = assert_raises(Violation) { build(io).read }

        assert_equal 1009, error.code
        assert_equal header.bytesize, io.input.pos
      end

      def test_frame_over_the_limit_is_message_too_big_through_the_gem
        assert_violation 1009, client(PROTOCOL::TextFrame, "x" * 200), max_message_size: 10
      end

      def test_ping_between_fragments_is_answered_and_the_message_completes
        bytes = client(PROTOCOL::TextFrame, "ab", finished: false) +
                client(PROTOCOL::PingFrame, "p") +
                client(PROTOCOL::ContinuationFrame, "cd")
        io = FakeIO.new(bytes)

        assert_equal "abcd", build(io).read
        assert_equal [0x8A, 0x01, "p".ord], io.written.bytes
      end

      def test_ping_arriving_when_the_message_has_no_room_left
        bytes = client(PROTOCOL::TextFrame, "abcd", finished: false) +
                client(PROTOCOL::PingFrame, "p") +
                client(PROTOCOL::ContinuationFrame, "", finished: true)

        assert_equal "abcd", build(FakeIO.new(bytes), max_message_size: 4).read
      end

      def test_within_the_limit_the_wait_is_never_called
        bytes = Array.new(PER_SECOND) { |i| client(PROTOCOL::TextFrame, i.to_s) }.join
        frames = build(FakeIO.new(bytes))

        assert_equal %w[0 1], [frames.read, frames.read]
      end

      def test_passing_the_limit_waits_for_the_next_window_and_delivers_every_message
        time = [0.0]
        waits = []
        bytes = Array.new(PER_SECOND + 1) { |i| client(PROTOCOL::TextFrame, i.to_s) }.join
        frames = build(FakeIO.new(bytes), clock: -> { time[0] }, wait: sleeping(waits, time))

        assert_equal %w[0 1 2], Array.new(PER_SECOND + 1) { frames.read }
        assert_nil frames.read
        assert_equal [1.0], waits
      end

      def test_the_wait_covers_only_the_time_left_in_the_window
        time = [0.0]
        waits = []
        bytes = Array.new(PER_SECOND + 1) { client(PROTOCOL::TextFrame, "x") }.join
        frames = build(FakeIO.new(bytes), clock: -> { time[0] }, wait: sleeping(waits, time))
        PER_SECOND.times { frames.read }
        time[0] = 0.7

        assert_equal "x", frames.read
        assert_equal 1, waits.size
        assert_in_delta 0.3, waits.first
      end

      def test_each_full_window_waits_once
        time = [0.0]
        waits = []
        bytes = Array.new((2 * PER_SECOND) + 1) { client(PROTOCOL::TextFrame, "x") }.join
        frames = build(FakeIO.new(bytes), clock: -> { time[0] }, wait: sleeping(waits, time))

        Array.new((2 * PER_SECOND) + 1) { frames.read }

        assert_equal [1.0, 1.0], waits
      end

      def test_a_close_during_the_wait_drops_the_message_and_ends_the_read
        bytes = Array.new(PER_SECOND + 1) { client(PROTOCOL::TextFrame, "x") }.join
        frames = build(FakeIO.new(bytes), clock: -> { 0.0 }, wait: ->(_seconds) { frames.close(1001) })
        PER_SECOND.times { frames.read }

        assert_nil frames.read
        assert_predicate frames, :closed?
      end

      def test_rate_limit_starts_a_new_window_after_one_second
        now = 0.0
        bytes = Array.new(PER_SECOND + 1) { client(PROTOCOL::TextFrame, "x") }.join
        frames = build(FakeIO.new(bytes), clock: -> { now })
        PER_SECOND.times { frames.read }
        now = 1.0

        assert_equal "x", frames.read
      end

      def test_pings_cannot_bypass_the_rate_limit
        bytes = Array.new(frame_limit + 1) { client(PROTOCOL::PingFrame, "") }.join

        assert_violation 1008, bytes
      end

      def test_empty_fragments_count_as_frames
        bytes = client(PROTOCOL::TextFrame, "", finished: false) +
                Array.new(frame_limit) { client(PROTOCOL::ContinuationFrame, "", finished: false) }.join

        assert_violation 1008, bytes
      end

      def test_concurrent_writes_do_not_interleave
        io = FakeIO.new
        frames = build(io)

        Sync do
          %w[aaaa bbbb].map { |text| Async { frames.write(text) } }.each(&:wait)
        end

        assert_equal %w[aaaa bbbb], server_texts(io.written).sort
      end

      def test_small_read_stays_within_the_allocation_budget
        bytes = Array.new(11) { client(PROTOCOL::TextFrame, "hi") }.join
        frames = build(FakeIO.new(bytes), messages_per_second: 100)
        # The first reads also allocate Ruby's method caches: one is not enough on 3.4.
        10.times { frames.read }
        before = GC.stat(:total_allocated_objects)
        frames.read
        allocated = GC.stat(:total_allocated_objects) - before

        assert_operator allocated, :<=, 10
      end

      private

      def frame_limit = PER_SECOND * Frames::FRAMES_PER_MESSAGE

      def build(io, max_message_size: 1024, messages_per_second: PER_SECOND, clock: -> { 0.0 }, wait: NO_WAIT)
        Frames.new(io:, max_message_size:, messages_per_second:, clock:, wait:)
      end

      def assert_violation(code, bytes, max_message_size: 1024)
        frames = build(FakeIO.new(bytes), max_message_size: max_message_size)
        error = assert_raises(Violation) { loop { break unless frames.read } }

        assert_equal code, error.code
      end

      # A wait that records its length and moves the fake clock on, as a real sleep would.
      def sleeping(waits, time)
        lambda do |seconds|
          waits << seconds
          time[0] += seconds
        end
      end

      def fragments(parts)
        last = parts.size - 1
        parts.each_with_index.map do |part, index|
          klass = index.zero? ? PROTOCOL::TextFrame : PROTOCOL::ContinuationFrame
          client(klass, part, finished: index == last)
        end.join
      end

      # Close bodies are raw here: the gem's CloseFrame#pack would reject a malformed one.
      def close_bytes(body)
        wire(PROTOCOL::Frame.new(true, opcode: PROTOCOL::CloseFrame::OPCODE, mask: MASK).pack(body))
      end

      def wire(frame)
        buffer = StringIO.new(String.new(encoding: Encoding::BINARY))
        ::Protocol::WebSocket::Framer.new(buffer).write_frame(frame)
        buffer.string
      end

      # A client frame as it goes on the wire: masked unless the test says otherwise.
      def client(klass, data = "", finished: true, flags: 0, mask: true)
        wire(klass.new(finished, flags: flags, mask: mask ? MASK : false).pack(data))
      end

      def server_texts(bytes)
        reader = ::Protocol::WebSocket::Framer.new(StringIO.new(bytes))
        texts = []
        loop { texts << reader.read_frame.unpack }
      rescue EOFError
        texts
      end
    end
  end
end
