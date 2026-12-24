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

      answer.is_a?(Array) ? answer : [answer, nil]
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

  def test_hands_the_actions_of_a_2xx_reply_to_the_handler
    body = '{"actions":[{"id":7,"action":"retry","job_id":42,"user":"ana"}]}'
    seen = []
    sender(http: FakeHttp.new([200, body])).start(on_actions: ->(list) { seen << list }) { { v: 1 } }.stop

    assert_equal [[{ "id" => 7, "action" => "retry", "job_id" => 42, "user" => "ana" }]], seen
  end

  def test_an_invalid_empty_or_old_reply_is_ignored_and_not_a_failure
    ["not json", "", nil].each do |body|
      seen = []
      logger = StringIO.new
      sender(http: FakeHttp.new([200, body]), logger:).start(on_actions: ->(list) { seen << list }) { { v: 1 } }.stop

      assert_empty seen
      refute_includes logger.string, "dropped"
    end
  end

  def test_an_oversized_2xx_reply_is_ignored_and_not_a_failure
    logger = StringIO.new
    http = FakeHttp.new([200, nil])
    sender(http:, logger:).start(on_actions: ->(_) { raise "never" }) { { v: 1 } }.stop

    refute_includes logger.string, "dropped"
  end

  def test_a_500_is_a_failure_and_its_body_is_not_read
    seen = []
    logger = StringIO.new
    sender(http: FakeHttp.new([500, '{"actions":[{"id":1}]}']), logger:)
      .start(on_actions: ->(list) { seen << list }) { { v: 1 } }.stop

    assert_empty seen
    assert_includes logger.string, "HTTP 500"
  end

  def test_the_next_batch_still_goes_out_after_a_handler_fails
    body = '{"actions":[{"id":1}]}'
    http = FakeHttp.new([200, body], [200, nil])
    logger = StringIO.new
    current = sender(http:, logger:).start(on_actions: ->(_) { raise "boom" }) { { v: 1 } }
    wait_until { http.calls.size >= 2 }
    current.stop

    assert_operator http.calls.size, :>=, 2
    assert_includes logger.string, "RuntimeError"
    refute_includes logger.string, "dropped"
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
