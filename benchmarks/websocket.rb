# frozen_string_literal: true

# The websocket scenario: memory per idle socket, echoes per second with N clients in series, and delivery latency
# of a publish to 1, 100 and 1 000 subscribers on one channel. One falcon process with the in-memory pub/sub.
#
#   RUBY_YJIT_ENABLE=1 bundle exec ruby websocket.rb
require "async"
require "async/semaphore"
require "net/http"
require "protocol/websocket"
require "securerandom"
require "socket"
require_relative "support/server"

module BenchWebsocket
  APP = BenchScenarios.app_path("boto", "websocket")
  IDLE_COUNTS = [1_000].freeze
  ECHO_CLIENTS = [1, 100, 1_000].freeze
  ECHO_ROUNDS = 20
  FANOUTS = [1, 100, 1_000].freeze
  PUBLISHES = 50
  PUBLISH_GAP = 0.02
  SETTLE_SECONDS = 2
  # macOS keeps the listen backlog at kern.ipc.somaxconn (128): more connects at once are reset.
  CONNECT_BATCH = 100
  TIMESTAMP = /"at":(\d+\.\d+)/
  KEY_BYTES = 16
  MASK_BYTES = 4
  KIB = 1024.0

  class Error < StandardError; end

  # One WebSocket client: the opening handshake, masked text frames out and the server's frames in.
  class Client
    attr_reader :latencies, :received

    def self.open(port, channel)
      socket = TCPSocket.new(BenchServer::HOST, port)
      socket.write(handshake_request(channel))
      status = read_headers(socket)
      raise Error, "handshake refused: #{status.strip}" unless status.start_with?("HTTP/1.1 101")

      new(socket)
    end

    def self.handshake_request(channel)
      key = [SecureRandom.bytes(KEY_BYTES)].pack("m0")
      "GET /live/#{channel} HTTP/1.1\r\nHost: bench\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" \
        "Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: #{key}\r\n\r\n"
    end

    # Returns the status line and consumes the rest of the response headers.
    def self.read_headers(socket)
      status = socket.gets.to_s
      loop do
        line = socket.gets
        break if line.nil? || line == "\r\n"
      end
      status
    end

    def initialize(socket)
      @socket = socket
      @framer = Protocol::WebSocket::Framer.new(socket)
      @latencies = []
      @received = 0
    end

    def send_stamp
      frame = Protocol::WebSocket::TextFrame.new(true, nil, mask: SecureRandom.bytes(MASK_BYTES))
      @framer.write_frame(frame.pack(%({"event":"message","data":{"at":#{now}}})))
    end

    # Sends one stamp and waits for its echo: a round trip with one message in flight.
    def echo_rounds(rounds)
      rounds.times do
        send_stamp
        read(@received + 1)
      end
    end

    # Records the latency of each stamped message until `expected` arrived; pings and other frames are skipped.
    def read(expected)
      while @received < expected
        frame = @framer.read_frame
        record(frame.payload) if frame.is_a?(Protocol::WebSocket::TextFrame)
      end
    end

    def close = @socket.close

    private

    def record(payload)
      payload.scan(TIMESTAMP) do |(at)|
        @latencies << (now - at.to_f)
        @received += 1
      end
    end

    def now = Process.clock_gettime(Process::CLOCK_REALTIME)
  end

  module_function

  def run
    BenchServer.open(APP) do |server|
      report_idle(server)
      report_echo(server)
      report_fanout(server)
    end
  end

  def open_clients(port, count, channel)
    semaphore = Async::Semaphore.new(CONNECT_BATCH)
    Array.new(count) { |index| semaphore.async { Client.open(port, channel.call(index)) } }.map(&:wait)
  end

  def publish(port, channel)
    Net::HTTP.start(BenchServer::HOST, port) { |http| http.post("/publish/#{channel}", "") }
  end

  # Resident memory of the falcon processes (the group of the parent), in KiB.
  def rss(server)
    group = Process.getpgid(server.pid)
    `ps -A -o pgid=,rss=`.lines.map(&:split).select { |pgid, _| pgid.to_i == group }.sum { |_, kib| kib.to_i }
  end

  def settled_rss(server)
    sleep SETTLE_SECONDS
    rss(server)
  end

  def report_idle(server)
    base = settled_rss(server)
    puts "idle sockets      rss (MiB)   per socket (KiB)"
    puts format("%<count>-17d %<mib>-11.1f -", count: 0, mib: base / KIB)
    IDLE_COUNTS.each do |count|
      Sync do
        clients = open_clients(server.port, count, ->(index) { "idle#{index}" })
        total = settled_rss(server)
        puts format("%<count>-17d %<mib>-11.1f %<per>.1f", count:, mib: total / KIB, per: (total - base).fdiv(count))
        clients.each(&:close)
      end
    end
  end

  # Each client sends one stamp, waits for the echo and sends the next: echoes per second and round-trip latency.
  def report_echo(server)
    puts "\nclients in series   echoes/s   p50 (ms)   p99 (ms)"
    ECHO_CLIENTS.each do |count|
      Sync do |task|
        clients = open_clients(server.port, count, ->(index) { "echo#{count}-#{index}" })
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        clients.map { |client| task.async { client.echo_rounds(ECHO_ROUNDS) } }.each(&:wait)
        elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        latencies = clients.flat_map(&:latencies)
        rate = clients.sum(&:received) / elapsed
        p50 = percentile(latencies, 50)
        p99 = percentile(latencies, 99)
        puts format("%<count>-19d %<rate>-10.0f %<p50>-10.2f %<p99>.2f", count:, rate:, p50:, p99:)
        clients.each(&:close)
      end
    end
  end

  def report_fanout(server)
    puts "\nsubscribers/channel   p50 (ms)   p99 (ms)   deliveries"
    FANOUTS.each do |count|
      Sync do |task|
        clients = open_clients(server.port, count, ->(_index) { "fanout#{count}" })
        reading = clients.map { |client| task.async { client.read(PUBLISHES) } }
        PUBLISHES.times do
          publish(server.port, "fanout#{count}")
          sleep PUBLISH_GAP
        end
        reading.each(&:wait)
        latencies = clients.flat_map(&:latencies)
        p50 = percentile(latencies, 50)
        p99 = percentile(latencies, 99)
        deliveries = latencies.size
        puts format("%<count>-21d %<p50>-10.2f %<p99>-10.2f %<deliveries>d", count:, p50:, p99:, deliveries:)
        clients.each(&:close)
      end
    end
  end

  def percentile(values, rank)
    sorted = values.sort
    sorted[((rank / 100.0) * (sorted.size - 1)).round] * 1000
  end
end

BenchWebsocket.run if $PROGRAM_NAME == __FILE__
