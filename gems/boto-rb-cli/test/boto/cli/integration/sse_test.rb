# frozen_string_literal: true

require "test_helper"
require "support/sse_solution_helpers"
require "async"
require "async/http/client"
require "async/http/endpoint"
require "async/semaphore"
require "json"
require "timeout"

# Real `boto run` processes: the stream, the publish and the drain all go over localhost.
class Boto::CLI::IntegrationSseTest < Minitest::Test
  include SseSolutionHelpers

  TEST_LIMIT_SECONDS = 60
  ORDER_PATH = "/orders/1"
  SHIPPED = "shipped"
  JSON_HEADERS = { "content-type" => "application/json" }.freeze
  STREAMS = 5_000
  CONNECT_BATCH = 100
  LOAD_STREAMS = "max_connections: #{STREAMS}, max_per_client: #{STREAMS}"
  GATEWAY_PREFIX = "/#{PROJECT}"

  def test_a_publish_reaches_the_stream_reader
    with_server do |port, _pid|
      assert_status_reaches_reader(port, "")
    end
  end

  def test_the_gateway_in_development_serves_the_stream_under_the_service_path
    with_server(gateway: true) do |port, _pid|
      assert_status_reaches_reader(port, GATEWAY_PREFIX)
    end
  end

  def test_five_thousand_streams_each_get_one_event_and_the_drain_ends_them
    with_server(streams: LOAD_STREAMS) do |port, pid|
      Timeout.timeout(TEST_LIMIT_SECONDS) do
        Sync do
          client = client_for(port)
          counts = { ready: 0, received: 0, ended: 0, events: 0, mismatched: 0 }
          gate = Async::Semaphore.new(CONNECT_BATCH)
          readers = Array.new(STREAMS) { Async { open_and_read(client, gate, counts) } }

          sleep POLL_INTERVAL until counts[:ready] == STREAMS
          assert_equal({ "published" => true }, publish_status(client, "", SHIPPED))
          sleep POLL_INTERVAL until counts[:received] == STREAMS

          status = stop_and_wait(pid)
          readers.each(&:wait)
          assert_equal STREAMS, counts[:ended]
          assert_equal STREAMS, counts[:events], "each stream gets one event, and no more"
          assert_equal 0, counts[:mismatched]
          assert_equal 0, status.exitstatus
        end
      end
    end
  end

  private

  # Starts `boto run` on a fresh solution; the server is stopped in ensure if the test did not stop it.
  def with_server(streams: nil, gateway: false)
    Dir.mktmpdir do |root|
      dir = create_sse_solution(root, streams:)
      port = gateway ? add_gateway(dir) : free_port
      pid = spawn_boto(dir, *(gateway ? [] : ["--port", port.to_s]))
      begin
        wait_for_live(port, gateway ? "/" : HEALTH_PATH)
        yield port, pid
      ensure
        terminate(pid)
      end
    end
  end

  # A server the test already stopped is gone (ESRCH or ECHILD); the others get the same bounded wait.
  def terminate(pid)
    Process.kill("TERM", pid)
    stop_and_wait(pid)
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  end

  def client_for(port)
    Async::HTTP::Client.new(Async::HTTP::Endpoint.parse("http://#{HOST}:#{port}"))
  end

  # The headers arrive once the subscription is active, so a publish sent after them cannot be missed.
  def assert_status_reaches_reader(port, prefix)
    Timeout.timeout(TEST_LIMIT_SECONDS) do
      Sync do
        client = client_for(port)
        response = client.get("#{prefix}#{ORDER_PATH}/events", AUTH_HEADER)
        assert_equal 200, response.status
        assert_includes response.headers["content-type"].to_s, "text/event-stream"

        publisher = Async { publish_status(client, prefix, SHIPPED) }
        frame = read_frame(response, "status")
        assert_equal({ "published" => true }, publisher.wait)
        response.close

        assert_equal({ "status" => SHIPPED }, frame_data(frame))
      end
    end
  end

  def publish_status(client, prefix, status)
    response = client.post("#{prefix}#{ORDER_PATH}/status", AUTH_HEADER.merge(JSON_HEADERS),
                           JSON.generate(status: status))
    assert_equal 200, response.status
    JSON.parse(response.read)
  end

  # Reads until the event arrives, then to the end of the body, which the drain closes. The gate holds only the
  # connect and the headers: a burst of 5 000 connects overruns the listen backlog and the kernel resets them.
  def open_and_read(client, gate, counts)
    response = gate.acquire { client.get("#{ORDER_PATH}/events", AUTH_HEADER) }
    assert_equal 200, response.status
    counts[:ready] += 1
    frame = read_frame(response, "status")
    counts[:received] += 1
    count_frame(frame, counts)
    counts[:events] += read_to_drain_end(response).scan("event: ").size
    counts[:ended] += 1
  end

  def count_frame(frame, counts)
    counts[:events] += 1
    counts[:mismatched] += 1 unless frame_data(frame) == { "status" => SHIPPED }
  end

  # The drain closes the socket without the chunked terminator: the client sees the end with no boto.end and
  # reconnects (proposal 0044, section 15), so EOF is the expected end here.
  def read_to_drain_end(response)
    response.read.to_s
  rescue EOFError
    ""
  end

  def read_frame(response, event)
    buffer = +""
    response.body.each do |chunk|
      buffer << chunk
      frame = buffer[/^event: #{event}\n.*?\n\n/m]
      return frame if frame
    end
    flunk "the stream ended before the #{event} event: #{buffer.inspect}"
  end

  def frame_data(frame)
    JSON.parse(frame[/^data: (.*)$/, 1])
  end
end
