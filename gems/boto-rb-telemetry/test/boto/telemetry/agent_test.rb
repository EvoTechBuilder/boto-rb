# frozen_string_literal: true

require "test_helper"
require "support/telemetry_test_support"
require "support/local_http_server"
require "net/http"
require "boto/database"

class AgentTest < Minitest::Test
  include TelemetryTestSupport

  PARENT_HEADER = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
  TRACEPARENT_KEY = "HTTP_TRACEPARENT"
  BOOM = -> { raise "boom" }
  SLOW_SECONDS = 0.001

  def setup
    @agents = []
  end

  def teardown
    @agents.each(&:stop)
    return unless @database

    Boto::Database::QueryHook.unwatch(@database)
    @database.disconnect
  end

  def started(**)
    build_agent(**).tap do |agent|
      @agents << agent
      agent.start
    end
  end

  def serve(agent, app, env = request_env)
    agent.request(env, app)
  end

  def test_a_sampled_parent_keeps_the_trace_with_reason_parent_even_without_a_draw
    delivery = ManualDelivery.new
    agent = started(delivery:)
    serve(agent, answering, request_env(headers: { TRACEPARENT_KEY => PARENT_HEADER }))
    agent.flush

    trace = delivery.last[:traces].first
    assert_equal "parent", trace[:reason]
    assert_equal "00f067aa0ba902b7", trace[:parent_id]
    assert_equal "4bf92f3577b34da6a3ce929d0e0e4736", trace[:trace_id]
  end

  def test_an_unsampled_parent_follows_the_local_sample
    delivery = ManualDelivery.new
    agent = started(delivery:)
    serve(agent, answering, request_env(headers: { TRACEPARENT_KEY => PARENT_HEADER.sub("-01", "-00") }))
    agent.flush

    assert_empty delivery.last[:traces]
  end

  def test_outbound_calls_of_a_traced_request_become_http_spans_in_its_trace
    LocalHttpServer.open do |server|
      delivery = ManualDelivery.new
      agent = started(delivery:, sample: 1, outbound: :all)
      call = lambda do |_env|
        Net::HTTP.get_response(URI("http://127.0.0.1:#{server.port}/orders/7"))
        [200, {}, ["ok"]]
      end
      serve(agent, call)
      agent.flush

      span = delivery.last[:traces].first[:spans].first
      assert_equal "http", span[:kind]
      assert_match(%r{\AGET 127\.0\.0\.1:\d+/orders/:id 200\z}, span[:name])
      assert server.requests.last.headers.key?("traceparent")
    end
  end

  def test_outbound_policy_installs_the_http_spans_at_start
    started(outbound: :all)

    assert_includes Net::HTTP.ancestors, Boto::Telemetry::Instrumentation::HttpSpans::NetHttp
  end

  def test_counts_each_route_and_status_in_its_own_series
    delivery = ManualDelivery.new
    agent = started(delivery:)
    serve(agent, answering)
    serve(agent, answering)
    serve(agent, answering(404, route: nil))
    agent.flush

    assert_equal 2, routes_row(delivery.last, route: "/users/:id", status: 200)[:count]
    assert_equal 1, routes_row(delivery.last, route: nil, status: 404)[:count]
  end

  # The supervisor of --processes starts the app and stops it before forking, without serving.
  def test_stop_sends_no_last_batch_when_the_process_never_served
    batches = []
    delivery = Boto::Telemetry::Delivery::LocalSender.new(interval: 60, transport: ->(batch) { batches << batch })
    agent = build_agent(delivery:)
    agent.start
    agent.stop

    assert_empty batches
  end

  def test_stop_sends_the_last_batch_after_a_request
    batches = []
    delivery = Boto::Telemetry::Delivery::LocalSender.new(interval: 60, transport: ->(batch) { batches << batch })
    agent = build_agent(delivery:)
    agent.start
    serve(agent, answering)
    agent.stop

    assert_equal 1, routes_row(batches.last, route: "/users/:id", status: 200)[:count]
  end

  def test_a_request_without_matched_route_goes_to_the_route_less_series
    delivery = ManualDelivery.new
    agent = started(delivery:)
    serve(agent, answering(404, route: nil))
    agent.flush

    row = routes_row(delivery.last, route: nil, status: 404)
    assert_equal "GET", row[:verb]
    assert_equal 1, row[:count]
  end

  def test_a_500_with_an_error_counts_in_the_series_and_groups_the_error
    delivery = ManualDelivery.new
    agent = started(delivery:)
    serve(agent, answering(500, error: RuntimeError.new("down")))
    agent.flush

    batch = delivery.last
    assert_equal 1, routes_row(batch, route: "/users/:id", status: 500)[:count]
    assert_equal ["RuntimeError"], batch[:errors].map { |group| group[:class] }
    assert_equal "down", batch[:errors].first[:message]
  end

  def test_an_app_that_raises_is_counted_as_a_500_and_leaves_no_request_in_flight
    delivery = ManualDelivery.new
    agent = started(delivery:)
    assert_raises(RuntimeError) { serve(agent, ->(_env) { BOOM.call }) }
    agent.flush

    assert_equal 1, routes_row(delivery.last, route: nil, status: 500)[:count]
    assert_equal 0, delivery.last[:in_flight]
  end

  def test_repeated_errors_from_one_line_are_one_group
    delivery = ManualDelivery.new
    agent = started(delivery:)
    2.times { assert_raises(RuntimeError) { serve(agent, ->(_env) { BOOM.call }) } }
    agent.flush

    assert_equal [2], delivery.last[:errors].map { |group| group[:count] }
  end

  def test_a_sampled_request_keeps_its_trace_with_the_reason_sample
    delivery = ManualDelivery.new
    agent = started(sample: 1, delivery:)
    serve(agent, answering)
    agent.flush

    trace = delivery.last[:traces].first
    assert_equal "sample", trace[:reason]
    assert_equal "/users/42", trace[:path]
    assert_equal 200, trace[:status]
  end

  def test_a_request_is_not_kept_with_sample_zero_and_no_error_or_slowness
    delivery = ManualDelivery.new
    agent = started(sample: 0, delivery:)
    serve(agent, answering)
    agent.flush

    assert_empty delivery.last[:traces]
  end

  def test_an_error_keeps_a_trace_even_when_it_was_not_sampled
    delivery = ManualDelivery.new
    agent = started(sample: 0, delivery:)
    serve(agent, answering(500, error: RuntimeError.new("down")))
    agent.flush

    trace = delivery.last[:traces].first
    assert_equal "error", trace[:reason]
    assert_equal "/users/:id", trace[:route]
    assert_equal trace[:trace_id], delivery.last[:errors].first[:trace_id]
  end

  def test_a_slow_request_keeps_its_trace_even_when_it_was_not_sampled
    delivery = ManualDelivery.new
    agent = started(sample: 0, slow: SLOW_SECONDS, delivery:)
    serve(agent, ->(env) { spend(SLOW_SECONDS * 2) && answering.call(env) })
    agent.flush

    assert_equal "slow", delivery.last[:traces].first[:reason]
  end

  # Busy-waits instead of sleeping: the request must really take longer than the slow threshold.
  def spend(seconds)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    true while Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
    true
  end

  def test_development_keeps_every_trace
    delivery = ManualDelivery.new
    agent = started(sample: 0, all: true, delivery:)
    serve(agent, answering)
    agent.flush

    assert_equal "all", delivery.last[:traces].first[:reason]
  end

  def test_a_valid_traceparent_continues_the_trace_of_the_caller
    delivery = ManualDelivery.new
    agent = started(sample: 1, delivery:)
    serve(agent, answering, request_env(headers: { "HTTP_TRACEPARENT" => PARENT_HEADER }))
    agent.flush

    trace = delivery.last[:traces].first
    assert_equal "4bf92f3577b34da6a3ce929d0e0e4736", trace[:trace_id]
    assert_equal "00f067aa0ba902b7", trace[:parent_id]
  end

  def test_an_invalid_traceparent_is_ignored_and_the_trace_gets_new_ids
    delivery = ManualDelivery.new
    agent = started(sample: 1, delivery:)
    serve(agent, answering, request_env(headers: { "HTTP_TRACEPARENT" => "garbage" }))
    agent.flush

    trace = delivery.last[:traces].first
    assert_equal 32, trace[:trace_id].size
    assert_nil trace[:parent_id]
  end

  def test_the_trace_is_left_in_env_only_when_the_sampler_drew_it
    agent = started(sample: 1)
    env = request_env
    serve(agent, answering, env)

    assert_kind_of Boto::Telemetry::Tracing::Trace, env[Boto::Telemetry::Agent::TRACE_KEY]
  end

  def test_the_trace_of_the_request_is_the_current_one_while_the_app_runs
    agent = started(sample: 1)
    seen = nil
    serve(agent, lambda { |_env|
      seen = Boto::Telemetry::Tracing::Current.trace && :inside
      [200, {}, []]
    })

    assert_equal :inside, seen
    assert_nil Boto::Telemetry::Tracing::Current.trace
  end

  def test_a_request_without_a_trace_does_not_touch_env
    agent = started(sample: 0)
    env = request_env
    serve(agent, answering, env)

    refute env.key?(Boto::Telemetry::Agent::TRACE_KEY)
  end

  def database
    @database ||= Boto::Orm.connect("sqlite::memory:").tap do |pool|
      Boto::Database::QueryHook.watch(pool)
      pool.execute("CREATE TABLE users (id INTEGER PRIMARY KEY)")
    end
  end

  # Runs the same statement `times` times with different values, as an N+1 does.
  def querying(times, error: nil)
    pool = database # opened here, outside the request, so the CREATE TABLE is not counted in it
    lambda do |env|
      env["boto.route"] = "/users/:id"
      env["boto.error"] = error if error
      times.times { |id| pool.select("SELECT id FROM users WHERE id = #{id}") }
      [200, {}, ["ok"]]
    end
  end

  def test_a_statement_repeated_past_the_threshold_makes_a_group_and_keeps_its_trace
    delivery = ManualDelivery.new
    agent = started(delivery:, n_plus_one: 5)
    serve(agent, querying(5))
    agent.flush

    group = delivery.last[:n_plus_ones].first
    trace = delivery.last[:traces].first
    assert_equal 1, delivery.last[:n_plus_ones].size
    assert_equal ["GET", "/users/:id", 1, 5], group.values_at(:verb, :route, :count, :max_repeats)
    assert_equal "n_plus_one", trace[:reason]
    assert_equal group[:trace_id], trace[:trace_id]
  end

  def test_the_trace_kept_for_an_n_plus_one_without_a_draw_has_only_the_request_span
    delivery = ManualDelivery.new
    agent = started(delivery:, n_plus_one: 5)
    serve(agent, querying(5))
    agent.flush

    assert_empty delivery.last[:traces].first[:spans]
  end

  def test_a_statement_below_the_threshold_records_nothing
    delivery = ManualDelivery.new
    agent = started(delivery:, n_plus_one: 5)
    serve(agent, querying(4))
    agent.flush

    assert_empty delivery.last[:n_plus_ones]
    assert_empty delivery.last[:traces]
  end

  def test_n_plus_one_false_does_not_count
    delivery = ManualDelivery.new
    agent = started(delivery:, n_plus_one: false)
    serve(agent, querying(10))
    agent.flush

    assert_empty delivery.last[:n_plus_ones]
    assert_empty delivery.last[:traces]
  end

  def test_a_sampled_request_with_an_n_plus_one_gets_the_reason_n_plus_one_and_its_sql_spans
    delivery = ManualDelivery.new
    agent = started(delivery:, sample: 1, n_plus_one: 5)
    serve(agent, querying(5))
    agent.flush

    trace = delivery.last[:traces].first
    assert_equal "n_plus_one", trace[:reason]
    assert_equal 5, trace[:spans].count { |span| span[:kind] == "sql" }
  end

  def test_an_error_keeps_its_reason_over_the_n_plus_one
    delivery = ManualDelivery.new
    agent = started(delivery:, n_plus_one: 5)
    serve(agent, querying(5, error: RuntimeError.new("boom")))
    agent.flush

    assert_equal "error", delivery.last[:traces].first[:reason]
    assert_equal 1, delivery.last[:n_plus_ones].size
  end

  def test_a_request_without_statements_allocates_nothing_for_the_count
    agent = started(sample: 0, n_plus_one: 5)
    env = request_env
    response = [200, {}, []].freeze
    app = ->(_env) { response }
    3.times { serve(agent, app, env) } # the first requests allocate a little on their own
    # A per-request allocation would count thousands here; a handful come from the measurement itself.
    assert_operator allocations_during { 1000.times { serve(agent, app, env) } }, :<, 10
  end
end
