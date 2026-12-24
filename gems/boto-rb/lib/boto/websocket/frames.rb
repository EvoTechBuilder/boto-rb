# frozen_string_literal: true

require "protocol/websocket"

module Boto
  module WebSocket
    # Reads whole text messages from a client and writes frames to it, on the gem's Framer.
    # The client input is hostile: every frame is checked before it reaches the caller.
    class Frames
      FRAMES_PER_MESSAGE = 10
      CONTROL_FRAME_MAX = 125
      WINDOW = 1
      NORMAL_CLOSE = 1000
      GEM_OVERSIZE_PREFIX = "Invalid payload length"
      DEFAULT_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }.freeze
      DEFAULT_WAIT = ->(seconds) { sleep(seconds) }.freeze

      def initialize(io:, max_message_size:, messages_per_second:, clock: DEFAULT_CLOCK, wait: DEFAULT_WAIT)
        @framer = ::Protocol::WebSocket::Framer.new(io)
        @max_message_size = max_message_size
        @messages_per_second = messages_per_second
        @frame_limit = messages_per_second * FRAMES_PER_MESSAGE
        @clock = clock
        @wait = wait
        @mutex = Mutex.new
        @closed = false
        @fragments = nil
        @window_at = nil
        @frames = 0
        @messages = 0
      end

      # The next text message, or nil when the connection ended.
      def read
        until @closed
          frame = read_frame or break
          message = handle(frame)
          return message if message
        end
        nil
      end

      def write(text) = send_frame(::Protocol::WebSocket::TextFrame.new(true).pack(text))

      def ping = send_frame(::Protocol::WebSocket::PingFrame.new(true).pack)

      def close(code)
        @mutex.synchronize do
          return if @closed

          @closed = true
          @framer.write_frame(::Protocol::WebSocket::CloseFrame.new(true).pack(code, ""))
          @framer.flush
        end
      rescue StandardError
        # The client may already be gone (the server raises its own errors for that); the socket is closed either way.
        nil
      end

      def closed? = @closed

      private

      def send_frame(frame)
        @mutex.synchronize do
          next false if @closed

          @framer.write_frame(frame)
          @framer.flush
          true
        end
      end

      def read_frame
        frame = @framer.read_frame(frame_limit)
        count_frame
        check_frame(frame)
        frame
      rescue ::Protocol::WebSocket::ProtocolError => e
        raise gem_violation(e)
      rescue EOFError
        nil
      end

      # Control frames get 125 bytes even when the message has no room left, so they still arrive.
      def frame_limit
        remaining = @max_message_size - (@fragments&.bytesize || 0)
        [remaining, CONTROL_FRAME_MAX].max
      end

      def check_frame(frame)
        raise Violation.new(1002, "unmasked frame") unless frame.mask
        raise Violation.new(1002, "reserved flags") unless frame.flags.zero?
      end

      # shortcut: the gem has no code for an oversized frame, so its message is matched; drop this when it raises 1009
      def gem_violation(error)
        if error.message.start_with?(GEM_OVERSIZE_PREFIX)
          Violation.new(1009, "frame too big")
        else
          Violation.new(1002, "protocol error")
        end
      end

      def handle(frame)
        case frame
        when ::Protocol::WebSocket::PingFrame then pong(frame)
        when ::Protocol::WebSocket::PongFrame then nil
        when ::Protocol::WebSocket::CloseFrame then close_requested
        when ::Protocol::WebSocket::BinaryFrame then raise Violation.new(1003, "binary message")
        else data(frame)
        end
      end

      def pong(frame)
        send_frame(::Protocol::WebSocket::PongFrame.new(true).pack(frame.unpack))
        nil
      end

      # A malformed close body is treated as the end too: we answer 1000 and never read the body.
      def close_requested
        close(NORMAL_CLOSE)
        nil
      end

      def data(frame)
        payload = frame.unpack
        if frame.is_a?(::Protocol::WebSocket::ContinuationFrame)
          continuation(payload, frame.finished?)
        else
          start(payload, frame.finished?)
        end
      end

      def start(payload, finished)
        raise Violation.new(1002, "message started inside a fragmented one") if @fragments

        check_size(payload)
        return complete(payload) if finished

        @fragments = String.new(payload, encoding: Encoding::BINARY)
        nil
      end

      def continuation(payload, finished)
        raise Violation.new(1002, "continuation without a message") unless @fragments

        @fragments << payload
        check_size(@fragments)
        return nil unless finished

        message = @fragments
        @fragments = nil
        complete(message)
      end

      def complete(bytes)
        text = bytes.force_encoding(Encoding::UTF_8)
        raise Violation.new(1007, "invalid UTF-8") unless text.valid_encoding?

        text if admit_message?
      end

      def check_size(bytes)
        raise Violation.new(1009, "message too big") if bytes.bytesize > @max_message_size
      end

      def count_frame
        roll_window
        @frames += 1
        raise Violation.new(1008, "too many frames") if @frames > @frame_limit
      end

      # A message past the window's limit waits for the next window instead of closing the connection.
      # Returns false when the Frames was closed during the wait, so the message is not delivered.
      def admit_message?
        return true if (@messages += 1) <= @messages_per_second

        window_reopened?
      end

      def window_reopened?
        @wait.call(window_remaining)
        return false if @closed

        @window_at = @clock.call
        @frames = 0
        @messages = 1
        true
      end

      def window_remaining = [@window_at + WINDOW - @clock.call, 0].max

      def roll_window
        now = @clock.call
        return if @window_at && now - @window_at < WINDOW

        @window_at = now
        @frames = 0
        @messages = 0
      end
    end
  end
end
