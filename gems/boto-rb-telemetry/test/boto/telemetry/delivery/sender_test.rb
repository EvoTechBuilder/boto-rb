# frozen_string_literal: true

require "test_helper"
require "json"
require "stringio"
require "zlib"

class SenderTest < Minitest::Test
  Sender = Boto::Telemetry::Delivery::Sender
  URL = "http://gateway.test"

  # Records each call; each status is returned in order (an Exception is raised), then 200.
  class FakeHttp
    attr_reader :calls

    def initialize(*answers)
      @answers = answers
      @calls = []
    end

    def call(uri, body, headers, timeout)
      @calls << { uri: uri.to_s, body:, headers:, timeout: }
      answer = @answers.shift || 200
      raise answer if answer.is_a?(Exception)

      answer
    end
  end

  def setup
    @senders = []
  end

  # Stops every sender, so no thread outlives its test.
  def teardown
    @senders.each(&:stop)
  end

  def test_posts_gzipped_json_with_the_headers_and_url
    http = FakeHttp.new
    sender(http:, interval: 60).start { { version: 1 } }.stop
    call = http.calls.first

    assert_equal "http://gateway.test/ingest", call[:uri]
    assert_equal "application/json", call[:headers]["Content-Type"]
    assert_equal "gzip", call[:headers]["Content-Encoding"]
    assert_equal "Bearer secret", call[:headers]["Authorization"]
    assert_equal({ "version" => 1 }, JSON.parse(Zlib.gunzip(call[:body])))
  end

  def test_sends_again_every_interval
    http = FakeHttp.new
    sender(http:).start { { version: 1 } }

    wait_until { http.calls.size >= 2 }

    assert_operator http.calls.size, :>=, 2
  end

  def test_failures_are_counted_and_warned_once
    logger = StringIO.new
    http = FakeHttp.new(503, 429, RuntimeError.new("timeout"))
    sender = sender(http:, logger:, clock: -> { 0.0 }).start { { version: 1 } }

    wait_until { sender.failures >= 3 }

    assert_equal 3, sender.failures
    assert_equal 1, logger.string.lines.size
    assert_includes logger.string, "[boto] telemetry: batch dropped (HTTP 503)"
  end

  def test_stop_sends_the_last_batch_and_ends_the_thread
    http = FakeHttp.new
    sender = sender(http:, interval: 60).start { { last: true } }

    sender.stop

    assert_equal 1, http.calls.size
    refute_predicate sender.thread, :alive?
  end

  def test_stop_without_start_does_nothing
    sender(http: FakeHttp.new).stop
  end

  def test_rejects_a_url_that_is_not_http
    assert_raises(ArgumentError) { Sender.new(url: "ftp://gateway.test", token: "t") }
    assert_raises(ArgumentError) { Sender.new(url: "not a url", token: "t") }
    assert_raises(ArgumentError) { Sender.new(url: "http:///path", token: "t") }
  end

  def test_accepts_https
    assert_instance_of Sender, Sender.new(url: "https://gateway.test/", token: "t")
  end

  def test_rejects_an_interval_that_is_not_positive
    assert_raises(ArgumentError) { Sender.new(url: URL, token: "t", interval: 0) }
    assert_raises(ArgumentError) { Sender.new(url: URL, token: "t", interval: -1) }
  end

  private

  def sender(http: FakeHttp.new, interval: 0.01, logger: StringIO.new, clock: -> { 0.0 })
    Sender.new(url: URL, token: "secret", interval:, http:, logger:, clock:, timeout: 1).tap do |built|
      @senders << built
    end
  end

  # Generous on purpose: under the full suite the three failed sends can take longer than 0.2 s.
  def wait_until(limit = 1.0)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + limit
    sleep 0.005 until yield || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
  end
end
