# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "json"
require "stringio"

class TelemetryPluginTest < Minitest::Test
  PROJECT_DIR = "/apps/pedidos"
  TRACE_PARENT = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
  PARENT_TRACE_ID = "4bf92f3577b34da6a3ce929d0e0e4736"
  PARENT_SPAN_ID = "00f067aa0ba902b7"
  ERROR = OpenTelemetry::Trace::Status::ERROR
  EXPORT = OpenTelemetry::SDK::Trace::Export

  def setup
    OtelGlobals.reset
    @exporter = EXPORT::InMemorySpanExporter.new
    @processor = EXPORT::SimpleSpanProcessor.new(@exporter)
    @output = StringIO.new
    @plugins = []
  end

  def teardown
    @plugins.each(&:stop)
    OtelGlobals.reset
  end

  def plugin(env: {}, **options)
    options = { span_processor: @processor, output: @output }.merge(options)
    built = Boto::Plugins::Telemetry.new(env_name: "production", project_dir: PROJECT_DIR,
                                         env: Boto::Env.new(env), **options)
    @plugins << built
    built
  end

  def started(**options)
    plugin(**options).tap(&:start)
  end

  def answering(status = 200, route: nil, error: nil)
    lambda do |env|
      env["boto.route"] = route if route
      env["boto.error"] = error if error
      [status, {}, ["ok"]]
    end
  end

  def request(telemetry, app: answering, path: "/users/42", query: nil, headers: {})
    target = query ? "#{path}?#{query}" : path
    telemetry.call(Rack::MockRequest.env_for(target, method: "GET").merge(headers), app)
  end

  def span
    @exporter.finished_spans.last
  end

  def log_entry
    JSON.parse(@output.string.lines.last)
  end

  def test_names_the_span_after_the_matched_route
    request(started, app: answering(route: "/users/:id"))

    assert_equal "GET /users/:id", span.name
    assert_equal :server, span.kind
    assert_equal "/users/:id", span.attributes["http.route"]
  end

  def test_records_method_path_status_and_project
    request(started, app: answering(201, route: "/users/:id"))

    assert_equal "GET", span.attributes["http.request.method"]
    assert_equal "/users/42", span.attributes["url.path"]
    assert_equal 201, span.attributes["http.response.status_code"]
    assert_equal "pedidos", span.attributes["boto.project"]
  end

  def test_masks_sensitive_query_in_the_span
    request(started, query: "token=abc&page=2")

    assert_equal "token=[FILTERED]&page=2", span.attributes["url.query"]
  end

  def test_leaves_the_query_out_when_there_is_none
    request(started)

    refute span.attributes.key?("url.query")
  end

  def test_unmatched_request_keeps_the_method_as_name
    request(started, app: answering(404))

    assert_equal "GET", span.name
    refute span.attributes.key?("http.route")
    assert_equal 404, span.attributes["http.response.status_code"]
  end

  def test_error_from_the_app_is_recorded_on_the_span
    error = RuntimeError.new("database is down")
    request(started, app: answering(500, route: "/users/:id", error: error))

    assert_equal ERROR, span.status.code
    assert_equal ["exception"], span.events.map(&:name)
  end

  def test_server_error_without_exception_is_marked_as_error
    request(started, app: answering(503))

    assert_equal ERROR, span.status.code
    assert_empty Array(span.events)
  end

  def test_successful_request_is_not_an_error
    request(started)

    assert_equal OpenTelemetry::Trace::Status::UNSET, span.status.code
  end

  def test_incoming_traceparent_becomes_the_parent
    request(started, headers: { "HTTP_TRACEPARENT" => TRACE_PARENT })

    assert_equal PARENT_TRACE_ID, span.trace_id.unpack1("H*")
    assert_equal PARENT_SPAN_ID, span.parent_span_id.unpack1("H*")
  end

  def test_log_line_carries_the_span_trace_id
    request(started, app: answering(route: "/users/:id"))

    entry = log_entry
    assert_equal span.trace_id.unpack1("H*"), entry["trace_id"]
    assert_equal span.span_id.unpack1("H*"), entry["span_id"]
    assert_equal "/users/:id", entry["route"]
    assert_equal "pedidos", entry["project"]
  end

  def test_log_line_is_flushed_right_away
    output = FlushCounter.new
    request(started(output: output))

    assert_equal 1, output.flushes
  end

  # Records flushes, so the test proves each line leaves the buffer before the next request.
  class FlushCounter < StringIO
    attr_reader :flushes

    def flush
      @flushes = (@flushes || 0) + 1
      super
    end
  end

  def test_without_exporter_and_log_requests_and_operations_pass_through
    telemetry = started(span_processor: nil, log: false)
    response = [204, {}, []]

    assert_same response, telemetry.call({ "REQUEST_METHOD" => "GET" }, ->(_env) { response })
    refute Boto::Telemetry::OperationTracing.active?
    assert_empty @exporter.finished_spans
    assert_empty @output.string
  end

  def test_log_false_writes_nothing
    request(started(log: false))

    assert_empty @output.string
  end

  def test_without_endpoint_the_sdk_is_not_configured
    telemetry = plugin(span_processor: nil)
    telemetry.start
    request(telemetry)

    refute_kind_of OpenTelemetry::SDK::Trace::TracerProvider, OpenTelemetry.tracer_provider
    refute log_entry.key?("trace_id")
    assert_equal 200, log_entry["status"]
  end

  def test_with_endpoint_the_sdk_uses_an_otlp_exporter
    telemetry = plugin(span_processor: nil,
                       env: { "OTEL_EXPORTER_OTLP_ENDPOINT" => "http://collector:4318" })
    telemetry.start

    assert_kind_of OpenTelemetry::SDK::Trace::TracerProvider, OpenTelemetry.tracer_provider
  end

  def test_service_name_comes_from_the_environment_or_the_project
    named = started(env: { "OTEL_SERVICE_NAME" => "pedidos-api" })
    assert_equal "pedidos-api", service_name
    named.stop

    OtelGlobals.reset
    started
    assert_equal "pedidos", service_name
  end

  def test_stop_is_safe_to_call_twice
    telemetry = started

    telemetry.stop
    assert_nil telemetry.stop
  end

  def test_unknown_instrument_names_the_accepted_ones
    error = assert_raises(ArgumentError) { plugin(instrument: %i[nada]) }

    assert_includes error.message, ":nada"
    assert_includes error.message, "pg"
  end

  def test_instrument_without_its_gem_names_the_gem
    error = assert_raises(ArgumentError) { plugin(instrument: %i[pg]) }

    assert_includes error.message, %("opentelemetry-instrumentation-pg")
    assert_includes error.message, "Gemfile"
  end

  def test_rejects_options_of_the_wrong_type
    assert_raises(ArgumentError) { plugin(filter: "token") }
    assert_raises(ArgumentError) { plugin(instrument: :pg) }
    assert_raises(ArgumentError) { plugin(log: "yes") }
    assert_raises(ArgumentError) { plugin(metrics: "yes") }
  end

  def test_metrics_reader_is_registered_on_the_sdk_meter_provider
    sink = MetricsSink.new
    started(metric_reader: sink)

    assert_kind_of OpenTelemetry::SDK::Metrics::MeterProvider, OpenTelemetry.meter_provider
    assert_includes OpenTelemetry.meter_provider.metric_readers, sink
  end

  def test_counter_reaches_the_metrics_reader
    sink = MetricsSink.new
    started(metric_reader: sink)
    OpenTelemetry.meter_provider.meter("boto.test").create_counter("boto.test.hits").add(1)
    sink.pull

    assert_equal ["boto.test.hits"], sink.metric_snapshots.map(&:name)
  end

  def test_metrics_false_keeps_the_api_no_op_meter_provider
    started(metrics: false, metric_reader: MetricsSink.new)

    refute_kind_of OpenTelemetry::SDK::Metrics::MeterProvider, OpenTelemetry.meter_provider
    assert_kind_of OpenTelemetry::SDK::Trace::TracerProvider, OpenTelemetry.tracer_provider
  end

  def test_without_endpoint_the_meter_provider_stays_the_api_no_op
    plugin(span_processor: nil).start

    refute_kind_of OpenTelemetry::SDK::Metrics::MeterProvider, OpenTelemetry.meter_provider
  end

  def test_endpoint_configures_an_otlp_metrics_reader
    telemetry = plugin(span_processor: nil, env: { "OTEL_EXPORTER_OTLP_ENDPOINT" => "http://collector:4318" })
    telemetry.start

    assert_kind_of OpenTelemetry::SDK::Metrics::MeterProvider, OpenTelemetry.meter_provider
    assert_kind_of OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader,
                   OpenTelemetry.meter_provider.metric_readers.first
  end

  def test_invalid_export_interval_fails_the_boot
    telemetry = plugin(span_processor: nil,
                       env: { "OTEL_EXPORTER_OTLP_ENDPOINT" => "http://collector:4318",
                              "OTEL_METRIC_EXPORT_INTERVAL" => "soon" })

    assert_raises(ArgumentError) { telemetry.start }
  end

  def test_last_stop_shuts_down_the_metrics_reader
    sink = MetricsSink.new
    started(metric_reader: sink).stop

    assert_equal 1, sink.shutdowns
  end

  def test_traces_and_metrics_share_the_service_and_the_instance
    started(metric_reader: MetricsSink.new)
    attributes = OpenTelemetry.meter_provider.resource.attribute_enumerator.to_h

    assert_equal OpenTelemetry.tracer_provider.resource.attribute_enumerator.to_h, attributes
    assert_equal "pedidos", attributes["service.name"]
    assert_equal Boto::Telemetry::Instance.id, attributes[Boto::Telemetry::Instance::ID_KEY]
  end

  def test_integration_with_a_boto_app
    app = build_boto_app
    app.start
    @plugins << app
    response = Rack::MockRequest.new(app).get("/users/42")

    assert_equal 200, response.status
    assert_equal "GET /users/:id", span.name
    assert_equal "/users/:id", log_entry["route"]
  end

  def test_integration_500_is_an_error_span_with_the_exception
    app = build_boto_app
    app.start
    @plugins << app
    response = Rack::MockRequest.new(app).get("/boom")

    assert_equal 500, response.status
    assert_equal "GET /boom", span.name
    assert_equal ERROR, span.status.code
    assert_equal ["exception"], span.events.map(&:name)
  end

  private

  def service_name
    OpenTelemetry.tracer_provider.resource.attribute_enumerator.to_h["service.name"]
  end

  def build_boto_app
    Boto::App.new(namespace: TelemetryShop, plugins: [plugin], env_name: "production",
                  error_output: StringIO.new)
  end
end

module TelemetryShop
  class UserShow < Boto::Endpoint
    get "/users/:id"
    param :id, Integer
    def call(id:) = { id: id }
  end

  class Boom < Boto::Endpoint
    get "/boom"
    def call = raise("database is down")
  end
end
