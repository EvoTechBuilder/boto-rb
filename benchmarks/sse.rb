# frozen_string_literal: true

# The sse scenario (proposal 0044, section 18): memory per idle stream, CPU while idle, delivery latency with
# 1, 100 and 1 000 subscribers on one channel, deliveries per second, and a stalled reader next to live ones.
# One falcon process with the in-memory pub/sub; the Redis store and several processes are not measured here.
#
#   RUBY_YJIT_ENABLE=1 bundle exec ruby sse.rb
require "async"
require "async/semaphore"
require "net/http"
require "socket"
require_relative "support/server"

module BenchSse
  APP = BenchScenarios.app_path("boto", "sse")
  IDLE_COUNTS = [1_000, 5_000].freeze
  FANOUTS = [1, 100, 1_000].freeze
  PUBLISHES = 50
  BURST_EVENTS = 200
  BURST_SUBSCRIBERS = 1_000
  # macOS keeps the listen backlog at kern.ipc.somaxconn (128): more connects at once are reset.
  CONNECT_BATCH = 100
  SETTLE_SECONDS = 2
  CPU_SAMPLE_SECONDS = 5
  PUBLISH_GAP = 0.02
  READ_SIZE = 16_384
  TIMESTAMP = /"at":(\d+\.\d+)/
  KIB = 1024.0

  # One open stream: a socket that has sent the request and read the headers.
  class Reader
    attr_reader :latencies, :received

    def initialize(socket)
      @socket = socket
      @latencies = []
      @received = 0
    end

    def self.open(port, channel)
      socket = TCPSocket.new(BenchServer::HOST, port)
      socket.write("GET /channels/#{channel} HTTP/1.1\r\nHost: bench\r\nAccept: text/event-stream\r\n\r\n")
      socket.readpartial(READ_SIZE) # the status line, the headers and the retry frame
      new(socket)
    end

    # Records the latency of each event until `expected` arrived; heartbeats and chunk sizes are skipped.
    def read(expected)
      while @received < expected
        @socket.readpartial(READ_SIZE).scan(TIMESTAMP) do |(at)|
          @latencies << (Process.clock_gettime(Process::CLOCK_REALTIME) - at.to_f)
          @received += 1
        end
      end
    end

    def close = @socket.close
  end

  module_function

  def run
    BenchServer.open(APP) do |server|
      report_idle(server)
      report_fanout(server)
      report_burst(server)
      report_stalled_reader(server)
    end
  end

  def open_readers(port, count, channel)
    semaphore = Async::Semaphore.new(CONNECT_BATCH)
    Array.new(count) { |index| semaphore.async { Reader.open(port, channel.call(index)) } }.map(&:wait)
  end

  def publish(port, channel)
    Net::HTTP.start(BenchServer::HOST, port) { |http| http.post("/publish/#{channel}", "") }
  end

  # Resident memory of the falcon processes (the group of the parent), in KiB.
  def rss(server)
    group = Process.getpgid(server.pid)
    `ps -A -o pgid=,rss=`.lines.map(&:split).select { |pgid, _| pgid.to_i == group }.sum { |_, kib| kib.to_i }
  end

  def cpu(server)
    group = Process.getpgid(server.pid)
    `ps -A -o pgid=,%cpu=`.lines.map(&:split).select { |pgid, _| pgid.to_i == group }.sum { |_, cpu| cpu.to_f }
  end

  def report_idle(server)
    base = settled_rss(server)
    puts "idle streams      rss (MiB)   per stream (KiB)   cpu idle (%)"
    puts format("%-17d %-11.1f %-18s %.1f", 0, base / KIB, "-", cpu(server))
    IDLE_COUNTS.each do |count|
      Sync do
        readers = open_readers(server.port, count, ->(index) { "idle#{index}" })
        total = settled_rss(server)
        sleep CPU_SAMPLE_SECONDS
        puts format("%-17d %-11.1f %-18.1f %.1f", count, total / KIB, (total - base).fdiv(count), cpu(server))
        readers.each(&:close)
      end
    end
  end

  def settled_rss(server)
    sleep SETTLE_SECONDS
    rss(server)
  end

  def report_fanout(server)
    puts "\nsubscribers/channel   p50 (ms)   p99 (ms)   deliveries"
    FANOUTS.each do |count|
      Sync do |task|
        readers = open_readers(server.port, count, ->(_index) { "fanout#{count}" })
        reading = readers.map { |reader| task.async { reader.read(PUBLISHES) } }
        PUBLISHES.times do
          publish(server.port, "fanout#{count}")
          sleep PUBLISH_GAP
        end
        reading.each(&:wait)
        latencies = readers.flat_map(&:latencies)
        puts format("%-21d %-10.2f %-10.2f %d", count, percentile(latencies, 50), percentile(latencies, 99),
                    latencies.size)
        readers.each(&:close)
      end
    end
  end

  # Publishes BURST_EVENTS back to back to BURST_SUBSCRIBERS readers of one channel and counts deliveries per second.
  def report_burst(server)
    Sync do |task|
      readers = open_readers(server.port, BURST_SUBSCRIBERS, ->(_index) { "burst" })
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      reading = readers.map { |reader| task.async { reader.read(BURST_EVENTS) } }
      BURST_EVENTS.times { publish(server.port, "burst") }
      reading.each(&:wait)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      deliveries = readers.sum(&:received)
      puts format("\nburst: %d events to %d subscribers, %d deliveries in %.2f s = %.0f deliveries/s",
                  BURST_EVENTS, BURST_SUBSCRIBERS, deliveries, elapsed, deliveries / elapsed)
      readers.each(&:close)
    end
  end

  # One reader never reads; the others on the same channel must keep their latency.
  def report_stalled_reader(server)
    Sync do |task|
      stalled = Reader.open(server.port, "slow")
      readers = open_readers(server.port, FANOUTS[1], ->(_index) { "slow" })
      reading = readers.map { |reader| task.async { reader.read(PUBLISHES) } }
      PUBLISHES.times do
        publish(server.port, "slow")
        sleep PUBLISH_GAP
      end
      reading.each(&:wait)
      latencies = readers.flat_map(&:latencies)
      puts format("\nstalled reader next to %d live ones: p50 %.2f ms, p99 %.2f ms",
                  readers.size, percentile(latencies, 50), percentile(latencies, 99))
      (readers + [stalled]).each(&:close)
    end
  end

  def percentile(values, rank)
    sorted = values.sort
    sorted[((rank / 100.0) * (sorted.size - 1)).round] * 1000
  end
end

BenchSse.run if $PROGRAM_NAME == __FILE__
