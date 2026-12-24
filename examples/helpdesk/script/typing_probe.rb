# frozen_string_literal: true

# Checks the typing flags of the served app: six listeners (agents and the customer) open the typing socket of one
# ticket, and the kernel spreads them over the processes. The customer's socket sends a flag and closes, and every
# listener must get the flag with the customer's user_id, then the one that says the customer stopped. Exits 1 with a
# reason on stderr.
# Run with the deployment bundle: PORT, TICKET_ID, CUSTOMER_TOKEN and AGENT_TOKEN in the environment.
require "json"
require "securerandom" # the gem masks the frames with it and does not load it
require "socket"
require "protocol/websocket"

module TypingProbe
  HOST = "127.0.0.1"
  LISTENERS = 6
  TIMEOUT = 10
  SWITCHING_PROTOCOLS = 101
  HEAD_END = "\r\n\r\n"
  TYPING = "typing"

  class Failure < StandardError; end

  # One socket of the typing endpoint; the token rides in a subprotocol, as the browsers send it.
  class Socket
    def self.open(port, ticket, token)
      socket = TCPSocket.new(HOST, port)
      socket.write(request(port, ticket, token))
      status = read_status(socket)
      raise Failure, "the typing socket refused the handshake with HTTP #{status}" unless status == SWITCHING_PROTOCOLS

      new(socket)
    end

    def self.request(port, ticket, token)
      bearer = [token].pack("m0").tr("+/", "-_").delete("=")
      "GET /tickets/#{ticket}/typing HTTP/1.1\r\nHost: #{HOST}:#{port}\r\nUpgrade: websocket\r\n" \
        "Connection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n" \
        "Sec-WebSocket-Protocol: boto.v1, boto.bearer.#{bearer}#{HEAD_END}"
    end

    # One byte at a time, so nothing after the blank line (the first frames) is taken from the socket.
    def self.read_status(socket)
      head = +""
      head << readable_byte(socket) until head.end_with?(HEAD_END)
      head.lines.first.split[1].to_i
    end

    def self.readable_byte(socket)
      raise Failure, "no handshake response within #{TIMEOUT} s" unless socket.wait_readable(TIMEOUT)

      socket.read(1) || raise(EOFError, "the socket closed during the handshake")
    end

    def initialize(socket)
      @socket = socket
      @framer = Protocol::WebSocket::Framer.new(socket)
    end

    def send_typing(active)
      text = JSON.generate({ "event" => TYPING, "data" => { "active" => active } })
      @framer.write_frame(Protocol::WebSocket::TextFrame.new(true, mask: true).pack(text))
      @framer.flush
    end

    # The data of the next typing event, skipping the other events; a silent socket fails at the deadline.
    def next_typing(deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + TIMEOUT)
      loop do
        remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        unless remaining.positive? && @socket.wait_readable(remaining)
          raise Failure, "no typing event within #{TIMEOUT} s"
        end

        event = read_event
        return event["data"] if event["event"] == TYPING
      end
    end

    def close = @socket.close

    private

    # Answers a ping on the way, so the server does not drop the probe for a silent client.
    def read_event
      frame = @framer.read_frame
      raise Failure, "the socket closed before the event" unless frame

      if frame.is_a?(Protocol::WebSocket::PingFrame)
        @framer.write_frame(Protocol::WebSocket::PongFrame.new(true, mask: true).pack(frame.unpack))
        @framer.flush
        return read_event
      end
      JSON.parse(frame.unpack.dup.force_encoding(Encoding::UTF_8))
    end
  end

  module_function

  def run(port:, ticket:, customer:, agent:)
    customer_id = user_id(customer)
    sockets = []
    listeners = Array.new(LISTENERS) { |index| open_socket(sockets, port, ticket, index.even? ? customer : agent) }
    sender = open_socket(sockets, port, ticket, customer)
    sender.send_typing(true)
    expect_all(listeners, { "user_id" => customer_id, "active" => true })
    sender.close
    expect_all(listeners, { "user_id" => customer_id, "active" => false })
    puts "typing probe: the flag of user #{customer_id} reached all #{LISTENERS} listeners, on and off"
  ensure
    sockets&.each(&:close)
  end

  def open_socket(sockets, port, ticket, token)
    Socket.open(port, ticket, token).tap { sockets << it }
  end

  def expect_all(listeners, expected)
    listeners.each_with_index do |listener, index|
      data = listener.next_typing
      raise Failure, "listener #{index} got #{data.inspect}, expected #{expected.inspect}" unless data == expected
    end
  end

  # The sub claim of the JWT: the user the flag must name.
  def user_id(token) = JSON.parse(token.split(".")[1].tr("-_", "+/").unpack1("m"))["sub"]
end

begin
  TypingProbe.run(port: ENV.fetch("PORT"), ticket: ENV.fetch("TICKET_ID"), customer: ENV.fetch("CUSTOMER_TOKEN"),
                  agent: ENV.fetch("AGENT_TOKEN"))
rescue TypingProbe::Failure, Errno::ECONNREFUSED, Errno::ECONNRESET, EOFError => e
  warn "typing probe failed: #{e.message}"
  exit 1
end
