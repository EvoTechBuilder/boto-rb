# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock"

class BrowserReceiverTest < Minitest::Test
  Receiver = Boto::Telemetry::Browser::Receiver
  Collector = Boto::Telemetry::Browser::Collector
  RateWindow = Boto::Telemetry::Browser::RateWindow
  TraceBuffer = Boto::Telemetry::Tracing::TraceBuffer
  OPERATIONS = Set["pedidos.ordersShow"].freeze
  NOW = Time.utc(2026, 12, 1, 12, 0, 0)
  ORIGIN = "http://example.org"
  REMOTE = "203.0.113.7"

  # Stands in for the store of :rate_limit: records the keys it sees and refuses when asked.
  class RecordingLimiter
    attr_reader :keys

    def initialize(refuse: false)
      @refuse = refuse
      @keys = []
    end

    def check!(key)
      @keys << key
      raise Boto::Error::TooManyRequests.new(60) if @refuse

      nil
    end
  end

  def setup
    @collector = Collector.new(routes: 200, traces: TraceBuffer.new, clock: -> { NOW })
    @limiter = RecordingLimiter.new
  end

  def test_accepts_a_same_origin_post_with_204_and_records_it
    assert_equal 204, request.first
    assert_equal ["/pedidos/:id"], @collector.drain[:pages].map { |row| row[:route] }.uniq
  end

  def test_accepts_an_origin_equal_to_the_scheme_and_host_of_the_request
    assert_equal 204, request(site: nil, origin: ORIGIN).first
  end

  def test_refuses_another_origin_with_403
    assert_equal 403, request(site: nil, origin: "http://evil.test").first
  end

  def test_refuses_a_post_with_neither_fetch_site_nor_origin_with_403
    assert_equal 403, request(site: nil).first
  end

  def test_refuses_a_cross_site_fetch_site_from_another_origin
    assert_equal 403, request(site: "cross-site", origin: "http://evil.test").first
  end

  def test_only_post_is_answered
    status, headers, = request(method: "GET")

    assert_equal 405, status
    assert_equal "POST", headers["allow"]
  end

  def test_content_type_outside_the_two_the_beacon_uses_is_415
    assert_equal 415, request(content_type: "text/html").first
    assert_equal 415, request(content_type: nil).first
  end

  def test_text_plain_and_json_with_a_charset_are_accepted
    assert_equal 204, request(content_type: "text/plain; charset=utf-8").first
    assert_equal 204, request(content_type: "application/json; charset=UTF-8").first
  end

  def test_declared_length_over_64_kib_is_413_without_reading
    assert_equal 413, request(body: "x" * (Boto::Telemetry::Browser::Payload::MAX_BYTES + 1)).first
  end

  def test_body_over_64_kib_without_a_declared_length_is_413
    assert_equal 413,
                 request(body: "x" * (Boto::Telemetry::Browser::Payload::MAX_BYTES + 1), declared_length: false).first
  end

  def test_body_of_exactly_64_kib_is_read
    body = valid_body + (" " * (Boto::Telemetry::Browser::Payload::MAX_BYTES - valid_body.bytesize))

    assert_equal 204, request(body:).first
  end

  def test_invalid_json_is_400
    assert_equal 400, request(body: "{not json").first
  end

  def test_refused_by_the_limit_is_429_and_counted_as_dropped
    status, headers, = request(limiter: RecordingLimiter.new(refuse: true))

    assert_equal 429, status
    assert_equal "60", headers["retry-after"]
    assert_equal 1, @collector.take_dropped
  end

  def test_the_limit_counts_the_client_ip
    request

    assert_equal [REMOTE], @limiter.keys
  end

  def test_the_limit_of_the_memory_window_stops_the_61st_post
    window = RateWindow.new(limit: 60, period: 60, clock: -> { 0.0 })
    results = Array.new(61) { request(limiter: window).first }

    assert_equal ([204] * 60) + [429], results
  end

  def test_forwarded_for_counts_only_behind_a_trusted_proxy
    client_ip = Boto::ClientIp.new(trusted_proxies: %w[10.0.0.0/8])
    request(remote: "10.0.0.5", forwarded: "198.51.100.9", client_ip:)

    assert_equal ["198.51.100.9"], @limiter.keys
  end

  def test_forwarded_for_from_an_untrusted_neighbour_is_ignored
    client_ip = Boto::ClientIp.new(trusted_proxies: %w[10.0.0.0/8])
    request(remote: REMOTE, forwarded: "198.51.100.9", client_ip:)

    assert_equal [REMOTE], @limiter.keys
  end

  def test_a_call_to_an_unknown_operation_is_dropped_but_the_post_is_kept
    body = JSON.generate(v: 1, route: "/pedidos", browser: "Chrome 131",
                         events: [{ t: "call", ref: "pedidos", op: "ordersDelete", status: 200, ms: 1 }])

    assert_equal 204, request(body:).first
    assert_empty @collector.drain[:browser_calls]
  end

  private

  def valid_body
    JSON.generate(v: 1, route: "/pedidos/:id", browser: "Chrome 131", events: [{ t: "view" }])
  end

  def request(body: valid_body, method: "POST", content_type: "text/plain", site: "same-origin", origin: nil,
              remote: REMOTE, forwarded: nil, declared_length: true, limiter: @limiter,
              client_ip: Boto::ClientIp.new)
    env = Rack::MockRequest.env_for("/_boto/rum", method:, input: body)
    env["CONTENT_TYPE"] = content_type if content_type
    env.delete("CONTENT_LENGTH") unless declared_length
    env["HTTP_SEC_FETCH_SITE"] = site if site
    env["HTTP_ORIGIN"] = origin if origin
    env["HTTP_X_FORWARDED_FOR"] = forwarded if forwarded
    env["REMOTE_ADDR"] = remote
    receiver(limiter:, client_ip:).call(env)
  end

  def receiver(limiter:, client_ip:)
    Receiver.new(collector: @collector, operations: OPERATIONS, filter: Boto::Telemetry::Filter.new, limiter:,
                 client_ip:)
  end
end
