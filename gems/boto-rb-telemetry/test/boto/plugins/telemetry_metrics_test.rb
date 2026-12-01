# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"

class TelemetryMetricsTest < Minitest::Test
  DURATION = "http.server.request.duration"
  ACTIVE = "http.server.active_requests"
  EXPORT = OpenTelemetry::SDK::Trace::Export

  def setup
    OtelGlobals.reset
    @sink = MetricsSink.new
    @exporter = EXPORT::InMemorySpanExporter.new
    @plugins = []
  end

  def teardown
    @plugins.each(&:stop)
    OtelGlobals.reset
  end

  def plugin(metrics: true, env: {})
    built = Boto::Plugins::Telemetry.new(
      env_name: "production", project_dir: "/apps/pedidos", env: Boto::Env.new(env),
      span_processor: EXPORT::SimpleSpanProcessor.new(@exporter), output: StringIO.new,
      metric_reader: @sink, metrics: metrics
    )
    @plugins << built
    built
  end

  def started(**options) = plugin(**options).tap(&:start)

  def answering(status = 200, route: nil, error: nil)
    lambda do |env|
      env["boto.route"] = route if route
      env["boto.error"] = error if error
      [status, {}, ["ok"]]
    end
  end

  def request(telemetry, app: answering(route: "/users/:id"), path: "/users/42", query: nil)
    target = query ? "#{path}?#{query}" : path
    telemetry.call(Rack::MockRequest.env_for(target, method: "GET", "HTTP_AUTHORIZATION" => "Bearer secret"), app)
  end

  def duration_point = @sink.points(DURATION).first

  def active_value = @sink.points(ACTIVE).first.value

  def test_request_duration_carries_the_route_status_method_and_project
    request(started)

    point = duration_point
    assert_equal 1, point.count
    assert_operator point.sum, :>, 0
    assert_equal({ "http.request.method" => "GET", "http.route" => "/users/:id",
                   "http.response.status_code" => 200, "boto.project" => "pedidos" }, point.attributes)
  end

  def test_unmatched_request_has_no_route
    request(started, app: answering(404))

    refute duration_point.attributes.key?("http.route")
    assert_equal 404, duration_point.attributes["http.response.status_code"]
  end

  def test_server_error_carries_the_exception_class
    request(started, app: answering(500, route: "/users/:id", error: RuntimeError.new("down")))

    assert_equal 500, duration_point.attributes["http.response.status_code"]
    assert_equal "RuntimeError", duration_point.attributes["error.type"]
  end

  def test_active_requests_is_one_during_the_request_and_zero_after
    seen = nil
    request(started, app: lambda do |env|
      seen = active_value
      answering.call(env)
    end)

    assert_equal 1, seen
    assert_equal 0, active_value
  end

  def test_raising_app_brings_active_back_to_zero_and_records_a_500
    telemetry = started

    assert_raises(RuntimeError) { request(telemetry, app: ->(_env) { raise "database is down" }) }

    assert_equal 0, active_value
    assert_equal 500, duration_point.attributes["http.response.status_code"]
    assert_equal "RuntimeError", duration_point.attributes["error.type"]
  end

  def test_metrics_false_exports_no_points_and_keeps_the_spans
    request(started(metrics: false))

    assert_empty @sink.points(DURATION)
    assert_empty @sink.points(ACTIVE)
    assert_equal 1, @exporter.finished_spans.size
  end

  def test_no_metric_carries_the_query_the_path_or_the_headers
    request(started, query: "token=abc")

    values = (@sink.points(DURATION) + @sink.points(ACTIVE)).flat_map { |point| point.attributes.values.map(&:to_s) }
    refute_empty values
    values.each do |value|
      refute_includes value, "token"
      refute_includes value, "abc"
      refute_includes value, "Bearer"
      refute_includes value, "/users/42"
    end
  end

  def test_integration_with_a_boto_app
    app = Boto::App.new(namespace: MetricsShop, plugins: [started], env_name: "production",
                        error_output: StringIO.new)
    response = Rack::MockRequest.new(app).get("/users/42")

    assert_equal 200, response.status
    assert_equal "/users/:id", duration_point.attributes["http.route"]
    assert_equal 0, active_value
  end

  def test_integration_500_is_recorded_with_its_class
    app = Boto::App.new(namespace: MetricsShop, plugins: [started], env_name: "production",
                        error_output: StringIO.new)
    response = Rack::MockRequest.new(app).get("/boom")

    assert_equal 500, response.status
    assert_equal "/boom", duration_point.attributes["http.route"]
    assert_equal "RuntimeError", duration_point.attributes["error.type"]
  end
end

module MetricsShop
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
