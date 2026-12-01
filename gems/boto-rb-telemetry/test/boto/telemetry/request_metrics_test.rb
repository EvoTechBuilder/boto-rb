# frozen_string_literal: true

require "test_helper"

class RequestMetricsTest < Minitest::Test
  BOUNDARIES = [0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1, 2.5, 5, 7.5, 10].freeze
  DURATION = "http.server.request.duration"
  ACTIVE = "http.server.active_requests"

  def setup
    @sink = MetricsSink.new
    @provider = OpenTelemetry::SDK::Metrics::MeterProvider.new
    @provider.add_metric_reader(Boto::Telemetry::Aggregations.prefer(@sink))
    @metrics = Boto::Telemetry::RequestMetrics.new(project: "pedidos", meter_provider: @provider)
  end

  def teardown
    @provider.shutdown
  end

  def env(route: nil)
    env = { "REQUEST_METHOD" => "GET", "PATH_INFO" => "/users/42", "QUERY_STRING" => "token=abc",
            "HTTP_AUTHORIZATION" => "Bearer secret" }
    env["boto.route"] = route if route
    env
  end

  def duration_point = @sink.points(DURATION).first

  def active_value = @sink.points(ACTIVE).first.value

  def test_finished_records_method_route_status_and_project
    @metrics.finished(env(route: "/users/:id"), 200, 0.02)

    point = duration_point
    assert_equal 1, point.count
    assert_equal({ "http.request.method" => "GET", "http.route" => "/users/:id",
                   "http.response.status_code" => 200, "boto.project" => "pedidos" }, point.attributes)
  end

  def test_unmatched_request_has_no_route
    @metrics.finished(env, 404, 0.01)

    refute duration_point.attributes.key?("http.route")
    assert_equal 404, duration_point.attributes["http.response.status_code"]
  end

  def test_error_is_named_by_its_class
    @metrics.finished(env(route: "/users/:id"), 500, 0.01, RuntimeError.new("down"))

    assert_equal "RuntimeError", duration_point.attributes["error.type"]
  end

  def test_error_left_in_the_env_is_named_by_its_class
    request = env(route: "/users/:id").merge("boto.error" => ArgumentError.new("bad"))
    @metrics.finished(request, 500, 0.01)

    assert_equal "ArgumentError", duration_point.attributes["error.type"]
  end

  def test_server_error_without_exception_is_named_by_status
    @metrics.finished(env, 503, 0.01)

    assert_equal "503", duration_point.attributes["error.type"]
  end

  def test_buckets_follow_the_semantic_convention
    @metrics.finished(env, 200, 0.01)

    assert_equal BOUNDARIES, duration_point.explicit_bounds
  end

  # The first record goes through the SDK; the next ones through the direct update of SecondsHistogram.
  def test_repeated_records_add_up_in_count_sum_buckets_min_and_max
    [0.003, 0.02, 0.02, 3.0, 12.0].each { |seconds| @metrics.finished(env(route: "/users/:id"), 200, seconds) }

    point = duration_point
    assert_equal 5, point.count
    assert_in_delta 15.043, point.sum
    assert_equal 0.003, point.min
    assert_equal 12.0, point.max
    expected = Array.new(BOUNDARIES.size + 1, 0)
    expected[0] = 1   # <= 0.005
    expected[2] = 2   # <= 0.025
    expected[11] = 1  # <= 5 (above 2.5)
    expected[14] = 1  # > 10
    assert_equal expected, point.bucket_counts
  end

  def test_unknown_method_is_recorded_as_other
    @metrics.finished(env.merge("REQUEST_METHOD" => "BREW"), 405, 0.001)

    assert_equal "_OTHER", duration_point.attributes["http.request.method"]
  end

  def test_track_counts_the_request_while_the_app_runs
    seen = nil
    response = @metrics.track(env) do
      seen = active_value
      [200, {}, []]
    end

    assert_equal 1, seen
    assert_equal 200, response[0]
    assert_equal 0, active_value
    assert_operator duration_point.sum, :>, 0
  end

  def test_track_brings_the_count_back_when_the_app_raises
    assert_raises(RuntimeError) { @metrics.track(env) { raise "boom" } }

    assert_equal 0, active_value
    assert_equal 500, duration_point.attributes["http.response.status_code"]
    assert_equal "RuntimeError", duration_point.attributes["error.type"]
  end

  def test_no_attribute_carries_the_query_the_path_or_headers
    @metrics.track(env(route: "/users/:id")) { [200, {}, []] }

    values = (@sink.points(DURATION) + @sink.points(ACTIVE)).flat_map { |point| point.attributes.values.map(&:to_s) }
    values.each do |value|
      refute_includes value, "token"
      refute_includes value, "abc"
      refute_includes value, "Bearer"
      refute_includes value, "/users/42"
    end
  end
end
