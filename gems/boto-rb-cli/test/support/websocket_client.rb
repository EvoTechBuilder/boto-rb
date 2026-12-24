# frozen_string_literal: true

require "json"
require "protocol/websocket"
require "socket"

# A minimal RFC 6455 client for the server tests: a blocking TCP socket where every read and write has a deadline,
# so a stuck server fails the test instead of hanging it. Frames come from the gem's Framer, masked like a client's.
class WebSocketClient
  class DeadlineExceeded < StandardError; end
  class UnexpectedFrame < StandardError; end

  HOST = "127.0.0.1"
  KEY = "dGhlIHNhbXBsZSBub25jZQ=="
  READ_TIMEOUT = 5
  SWITCHING_PROTOCOLS = 101
  HEAD_END = "\r\n\r\n"
  CHUNK = 16 * 1024
  FRAME = ::Protocol::WebSocket

  attr_reader :status, :headers, :body, :pings_answered

  # The handshake runs at once; a refused handshake leaves the status, headers and body for the test to read.
  def self.connect(port, path, headers: {}, protocols: [], respond_to_pings: true, upgrade: true)
    client = new(TCPSocket.new(HOST, port), respond_to_pings:)
    client.handshake(path, headers:, protocols:, upgrade:)
    client
  end

  def initialize(socket, respond_to_pings: true)
    @socket = socket
    @stream = DeadlineStream.new(socket, READ_TIMEOUT)
    @framer = FRAME::Framer.new(@stream)
    @respond_to_pings = respond_to_pings
    @pings_answered = 0
  end

  def handshake(path, headers:, protocols:, upgrade:)
    send_raw(request(path, headers, protocols, upgrade))
    @status, @headers = read_head
    @body = upgraded? ? nil : read_body
    self
  end

  def upgraded? = @status == SWITCHING_PROTOCOLS

  def send_event(name, data) = send_text(JSON.generate({ "event" => name, "data" => data }))

  def send_text(text) = send_frame(FRAME::TextFrame, text)

  # Masked frame of any class from the gem (TextFrame, BinaryFrame, PingFrame...), with the payload given.
  def send_frame(frame_class, payload = "")
    @framer.write_frame(frame_class.new(true, mask: true).pack(payload))
    @framer.flush
    self
  end

  # Raw bytes, for the cases a well-formed frame cannot express.
  def send_raw(bytes)
    @stream.write(bytes)
    self
  end

  # The next text message as a Hash. Pings are answered on the way; any other frame is an error.
  def read_event
    frame = next_frame
    raise UnexpectedFrame, "expected a text event, got #{frame.class}" unless frame.is_a?(FRAME::TextFrame)

    JSON.parse(frame.unpack.dup.force_encoding(Encoding::UTF_8))
  end

  # Reads until the server's close frame and returns its code. Events sent before it are skipped. An EOF with no
  # close frame raises EOFError, and a reset raises Errno::ECONNRESET: both fail the caller.
  def read_close
    loop do
      frame = next_frame
      return frame.unpack.first if frame.is_a?(FRAME::CloseFrame)
    end
  end

  # Keeps the connection alive for `seconds`, answering the pings. Returns once the time is up.
  def pump(seconds)
    deadline = monotonic_now + seconds
    while (left = deadline - monotonic_now).positive?
      @stream.timeout = left
      read_frame_answering_ping
    end
    nil
  rescue DeadlineExceeded
    nil
  ensure
    @stream.timeout = READ_TIMEOUT
  end

  def close
    @socket.close unless @socket.closed?
  end

  private

  # Skips the pings (answering them when the client is set to), so the caller only sees data and close frames.
  def next_frame
    loop do
      frame = read_frame_answering_ping
      return frame unless frame.is_a?(FRAME::PingFrame)
    end
  end

  # One frame per call, so a caller with a deadline (#pump) checks the time between the pings.
  def read_frame_answering_ping
    frame = @framer.read_frame
    answer_ping(frame) if frame.is_a?(FRAME::PingFrame) && @respond_to_pings
    frame
  end

  def answer_ping(frame)
    send_frame(FRAME::PongFrame, frame.unpack)
    @pings_answered += 1
  end

  def request(path, headers, protocols, upgrade)
    lines = ["GET #{path} HTTP/1.1", "Host: #{HOST}"]
    lines.concat(upgrade_headers(protocols)) if upgrade
    lines << "Connection: close"
    headers.each { |name, value| lines << "#{name}: #{value}" }
    "#{lines.join("\r\n")}#{HEAD_END}"
  end

  def upgrade_headers(protocols)
    lines = ["Upgrade: websocket", "Connection: Upgrade", "Sec-WebSocket-Key: #{KEY}", "Sec-WebSocket-Version: 13"]
    lines << "Sec-WebSocket-Protocol: #{protocols.join(', ')}" unless protocols.empty?
    lines
  end

  # One byte at a time, so nothing past the blank line is taken from the frames that follow a 101.
  def read_head
    head = +""
    head << (@stream.read(1) || raise(EOFError, "no response head")) until head.end_with?(HEAD_END)
    lines = head.split("\r\n")
    status = lines.first.split[1].to_i
    [status, lines.drop(1).to_h { |line| line.split(": ", 2).then { |name, value| [name.downcase, value] } }]
  end

  # The refusal carries its own length; the request asks for `Connection: close`, so reading to EOF is safe.
  def read_body
    length = @headers["content-length"]
    return @stream.read(length.to_i).to_s if length

    body = +""
    while (chunk = @stream.read(CHUNK))
      body << chunk
    end
    body
  end

  def monotonic_now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  # Reads and writes with a deadline on each wait, on top of the fiber scheduler when there is one.
  class DeadlineStream
    attr_accessor :timeout

    def initialize(socket, timeout)
      @socket = socket
      @timeout = timeout
      @buffer = String.new(encoding: Encoding::BINARY)
      @eof = false
    end

    # Like IO#read: up to `length` bytes, nil at EOF with nothing left.
    def read(length)
      return String.new(encoding: Encoding::BINARY) if length.zero?

      fill_to(length)
      return if @buffer.empty?

      @buffer.slice!(0, length)
    end

    def write(bytes)
      remaining = bytes.b
      until remaining.empty?
        written = @socket.write_nonblock(remaining, exception: false)
        if written == :wait_writable
          raise DeadlineExceeded, "write stuck for #{@timeout} s" unless @socket.wait_writable(@timeout)
        else
          remaining = remaining.byteslice(written..)
        end
      end
      self
    end

    def flush = self

    private

    def fill_to(length)
      until @buffer.bytesize >= length || @eof
        chunk = read_chunk
        if chunk.nil?
          @eof = true
        else
          @buffer << chunk
        end
      end
    end

    def read_chunk
      loop do
        chunk = @socket.read_nonblock(CHUNK, exception: false)
        return chunk unless chunk == :wait_readable
        raise DeadlineExceeded, "no data for #{@timeout} s" unless @socket.wait_readable(@timeout)
      end
    end
  end
end
