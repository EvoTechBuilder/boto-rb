# frozen_string_literal: true

require "test_helper"
require "support/local_http_server"
require "net/http"

# Async::HTTP is optional: its tests skip when the bundle does not have it.
ASYNC_HTTP_AVAILABLE = begin
  require "async"
  require "async/http/client"
  require "async/http/endpoint"
  true
rescue LoadError
  false
end

class HttpSpansTest < Minitest::Test
  HttpSpans = Boto::Telemetry::Instrumentation::HttpSpans
  Current = Boto::Telemetry::Tracing::Current
  Trace = Boto::Telemetry::Tracing::Trace
  TraceContext = Boto::Telemetry::Tracing::TraceContext
  Sender = Boto::Telemetry::Delivery::Sender

  TRACE_ID = "4bf92f3577b34da6a3ce929d0e0e4736"
  SPAN_ID = /\A\h{16}\z/

  def setup
    HttpSpans.install
  end

  def test_a_call_without_a_trace_sends_no_traceparent_and_records_nothing
    LocalHttpServer.open do |server|
      Net::HTTP.get_response(uri(server, "/products/42"))

      assert_nil server.requests.last.headers["traceparent"]
    end
  end

  def test_a_traced_call_records_an_http_span_and_sends_its_id_as_the_parent
    LocalHttpServer.open do |server|
      trace = traced { Net::HTTP.get_response(uri(server, "/products/42")) }
      span = trace.spans.first

      assert_equal 1, trace.spans.size
      assert_equal "http", span.kind
      assert_equal "GET 127.0.0.1:#{server.port}/products/:id 200", span.name
      assert_match SPAN_ID, span.id
      assert_equal TraceContext.format(TRACE_ID, span.id, true), server.requests.last.headers["traceparent"]
    end
  end

  def test_the_query_and_the_credentials_stay_out_of_the_span_name
    LocalHttpServer.open do |server|
      trace = traced { Net::HTTP.get_response(uri(server, "/search?token=secret")) }

      refute_includes trace.spans.first.name, "secret"
      assert_includes trace.spans.first.name, "/search"
    end
  end

  def test_an_unstarted_connection_records_one_span_not_two
    LocalHttpServer.open do |server|
      trace = traced do
        Net::HTTP.new("127.0.0.1", server.port).request(Net::HTTP::Get.new("/orders"))
      end

      assert_equal 1, trace.spans.size
      assert_equal 1, server.requests.size
    end
  end

  def test_propagate_none_records_the_span_without_the_header
    LocalHttpServer.open do |server|
      trace = traced(outbound: :none) { Net::HTTP.get_response(uri(server, "/orders")) }

      assert_equal 1, trace.spans.size
      assert_nil server.requests.last.headers["traceparent"]
    end
  end

  def test_propagate_list_sends_the_header_only_to_the_listed_hosts
    LocalHttpServer.open do |server|
      trace = traced(outbound: ["outro.servico"]) { Net::HTTP.get_response(uri(server, "/orders")) }

      assert_equal 1, trace.spans.size
      assert_nil server.requests.last.headers["traceparent"]

      traced(outbound: ["127.0.0.1"]) { Net::HTTP.get_response(uri(server, "/orders")) }
      assert server.requests.last.headers["traceparent"]
    end
  end

  def test_http_off_for_the_project_leaves_the_call_alone
    LocalHttpServer.open do |server|
      trace = traced(outbound: nil) { Net::HTTP.get_response(uri(server, "/orders")) }

      assert_empty trace.spans
      assert_nil server.requests.last.headers["traceparent"]
    end
  end

  def test_the_sender_of_the_agent_is_not_traced
    LocalHttpServer.open do |server|
      sender = Sender.new(url: "http://127.0.0.1:#{server.port}", token: "token", interval: 60)
      sender.start { { "version" => 1 } }
      sender.stop

      assert_equal 1, server.requests.size
      assert_nil server.requests.last.headers["traceparent"]
    end
  end

  def test_install_twice_prepends_once
    HttpSpans.install
    HttpSpans.install

    assert_equal 1, Net::HTTP.ancestors.count(HttpSpans::NetHttp)
  end

  def test_async_client_records_a_span_and_sends_the_traceparent
    skip "async-http is not in the bundle" unless ASYNC_HTTP_AVAILABLE

    LocalHttpServer.open do |server|
      trace = traced { async_get(server, "/orders/7") }

      assert_equal "GET 127.0.0.1:#{server.port}/orders/:id 200", trace.spans.first.name
      assert_equal TraceContext.format(TRACE_ID, trace.spans.first.id, true),
                   server.requests.last.headers["traceparent"]
    end
  end

  private

  def uri(server, path)
    URI("http://127.0.0.1:#{server.port}#{path}")
  end

  # Runs the block with a trace of the request in the current fiber, and returns that trace.
  def traced(outbound: :all)
    trace = Trace.new(trace_id: TRACE_ID, parent_id: nil, verb: "GET", path: "/", started_at: Time.now,
                      clock: Current::CLOCK, outbound:)
    previous = Current.set(trace)
    yield
    trace
  ensure
    Current.set(previous)
  end

  def async_get(server, path)
    Sync do
      client = Async::HTTP::Client.new(Async::HTTP::Endpoint.parse("http://127.0.0.1:#{server.port}"))
      client.get(path).read
    ensure
      client&.close
    end
  end
end
