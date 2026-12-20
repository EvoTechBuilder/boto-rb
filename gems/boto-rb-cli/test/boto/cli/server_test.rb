# frozen_string_literal: true

require "test_helper"
require "async"
require "async/http/internet"
require "socket"
require "stringio"
require "timeout"

class Boto::CLI::ServerTest < Minitest::Test
  HOST = "127.0.0.1"
  OK = [200, { "content-type" => "text/plain" }, ["done"]].freeze
  SLOW_SECONDS = 0.3
  SETTLE = 0.05
  IO_TIMEOUT = 1
  # The cut comes IO_TIMEOUT after the last byte; the bounds leave room for the reactor and the sleeps of the test.
  CUT_EARLIEST = IO_TIMEOUT * 0.5
  CUT_LATEST = 3
  CLIENT_LIMIT = 5
  POLL = 0.05
  MIDWAY_REQUEST = "GET / HTTP/1.1\r\nHost: #{HOST}\r\n".freeze
  FULL_REQUEST = "#{MIDWAY_REQUEST}\r\n".freeze

  # Records whether the app was told to drain, as Boto::App does.
  class DrainAwareApp
    attr_reader :draining

    def call(_env) = OK

    def drain!
      @draining = true
    end
  end

  def test_drain_finishes_requests_in_flight_and_refuses_new_connections
    port = free_port
    outcome = {}
    server = server_for(port, lambda { |_env|
      sleep SLOW_SECONDS
      OK
    })

    _, err = capture_io do
      server.run do
        task = Async::Task.current
        request = task.async { outcome[:status] = get(port) }
        sleep SETTLE
        drain = task.async { outcome[:drained] = server.drain(delay: 0, timeout: 5) }
        sleep SETTLE
        outcome[:refused] = refused?(port)
        [drain, request].each(&:wait)
      end
    end

    assert_equal 200, outcome[:status]
    assert outcome[:drained]
    assert outcome[:refused]
    refute_match(/IOError|unhandled/, err)
  end

  def test_drain_cuts_requests_that_outlast_the_timeout
    port = free_port
    outcome = {}
    server = server_for(port, lambda { |_env|
      sleep SLOW_SECONDS
      OK
    })
    started = monotonic_now

    server.run do
      request = Async::Task.current.async { outcome[:status] = safe_get(port) }
      sleep SETTLE
      outcome[:drained] = server.drain(delay: 0, timeout: 0.1)
      request.wait
    end

    refute outcome[:drained]
    assert_nil outcome[:status]
    assert_operator monotonic_now - started, :<, SLOW_SECONDS
  end

  def test_drain_keeps_accepting_during_the_delay
    port = free_port
    outcome = {}
    server = server_for(port, ->(_env) { OK })

    server.run do
      drain = Async::Task.current.async { server.drain(delay: 0.2, timeout: 0.1) }
      sleep SETTLE
      outcome[:during_delay] = reachable?(port)
      sleep 0.3
      outcome[:after_delay] = reachable?(port)
      drain.wait
    end

    assert outcome[:during_delay]
    refute outcome[:after_delay]
  end

  def test_drain_tells_apps_that_are_draining
    port = free_port
    app = DrainAwareApp.new
    server = server_for(port, app)

    server.run { server.drain(delay: 0, timeout: 0.1) }

    assert app.draining
  end

  def test_run_with_a_monitor_ends_once_drained
    port = free_port
    err = StringIO.new
    monitor = Boto::CLI::Server::ReactorMonitor.new(err: err, interval: 0.01, threshold: 10)
    server = Boto::CLI::Server.new({ port => ->(_env) { OK } }, host: HOST, monitor: monitor)

    server.run { server.drain(delay: 0, timeout: 0.1) }

    assert_empty err.string
  end

  def test_bind_opens_the_port_before_run
    port = free_port
    server = server_for(port, ->(_env) { OK })

    assert_same server, server.bind
    assert reachable?(port)

    server.drain(delay: 0, timeout: 0.1)
  end

  def test_io_timeout_cuts_a_client_that_stops_mid_headers
    port = free_port
    server = server_for(port, ->(_env) { OK }, io_timeout: IO_TIMEOUT)

    server.run do
      client = start_client(port, MIDWAY_REQUEST)
      wait_until_done(client)
      @data, @elapsed = client.value
    ensure
      server.drain(delay: 0, timeout: 1)
    end

    assert_cut_by_io_timeout(@elapsed)
  end

  def test_io_timeout_cuts_an_idle_keep_alive_connection
    port = free_port
    server = server_for(port, ->(_env) { OK }, io_timeout: IO_TIMEOUT)

    server.run do
      client = start_client(port, FULL_REQUEST)
      wait_until_done(client)
      @data, @elapsed = client.value
    ensure
      server.drain(delay: 0, timeout: 1)
    end

    assert_includes @data, "done"
    assert_cut_by_io_timeout(@elapsed)
  end

  def test_bound_port_serves_requests_once_run
    port = free_port
    outcome = {}
    server = server_for(port, ->(_env) { OK })

    server.bind
    server.run do
      outcome[:status] = get(port)
      server.drain(delay: 0, timeout: 1)
    end

    assert_equal 200, outcome[:status]
  end

  def test_drain_after_bind_closes_the_bound_listener
    port = free_port
    server = server_for(port, ->(_env) { OK })

    server.bind
    server.run { server.drain(delay: 0, timeout: 0.1) }

    refute reachable?(port)
  end

  private

  def server_for(port, app, **)
    Boto::CLI::Server.new({ port => app }, host: HOST, **)
  end

  # A plain thread (no reactor) sends the bytes, then reads until the server closes: the value is what it got and
  # how long the close took. The read is bounded, so a server that never cuts fails the test instead of hanging it.
  def start_client(port, bytes)
    Thread.new do
      socket = TCPSocket.new(HOST, port)
      started = monotonic_now
      socket.write(bytes)
      data = Timeout.timeout(CLIENT_LIMIT) { socket.read }
      [data, monotonic_now - started]
    ensure
      socket&.close
    end
  end

  # The reactor runs the server, so the test yields to it while the client thread works.
  def wait_until_done(client)
    sleep POLL while client.alive?
  end

  def assert_cut_by_io_timeout(elapsed)
    assert_operator elapsed, :>=, CUT_EARLIEST
    assert_operator elapsed, :<, CUT_LATEST
  end

  def free_port
    server = TCPServer.new(HOST, 0)
    server.addr[1]
  ensure
    server&.close
  end

  def get(port)
    internet = Async::HTTP::Internet.new
    response = internet.get("http://#{HOST}:#{port}/")
    response.read
    response.status
  ensure
    internet&.close
  end

  # A cut request ends the client side with an error instead of a response.
  def safe_get(port)
    get(port)
  rescue StandardError
    nil
  end

  def refused?(port)
    !reachable?(port)
  end

  def reachable?(port)
    TCPSocket.new(HOST, port).close
    true
  rescue Errno::ECONNREFUSED
    false
  end

  def monotonic_now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
