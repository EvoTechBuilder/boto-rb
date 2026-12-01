# frozen_string_literal: true

require "test_helper"
require "support/telemetry_test_support"
require "json"
require "stringio"
require "net/http"
require "boto/database"
require "sequel"

# A project with one endpoint that answers and one that raises, served through a real Boto::App.
module TelemetryFakes
  module Pedidos
    class Show < Boto::Endpoint
      get "/orders/:id"
      param :id, Integer
      def call(id:) = { id: }
    end

    class Explode < Boto::Endpoint
      get "/explode"
      def call = raise("boom")
    end
  end

  # Plugins named after the ones of a real project: the scope decides whether they wrap the routes or the endpoint.
  class Health < Boto::Plugin
    scope :global

    def call(env, app) = app.call(env)
  end

  class Audit < Boto::Plugin
    scope :global

    def call(env, app) = app.call(env)
  end

  class Auth < Boto::Plugin
    def call(env, app) = app.call(env)
  end
end

class TelemetryPluginTest < Minitest::Test
  include TelemetryTestSupport

  PROJECT_DIR = "/apps/pedidos"
  MONITOR_URL = "http://borda:3000"

  def setup
    @output = StringIO.new
    @plugins = []
  end

  def teardown
    @plugins.each(&:stop)
    @database&.disconnect
  end

  def plugin(env: {}, env_name: "production", **options)
    built = Boto::Plugins::Telemetry.new(env_name:, project_dir: PROJECT_DIR, env: Boto::Env.new(env),
                                         output: @output, **options)
    @plugins << built
    built
  end

  def started(**options)
    plugin(**options).tap(&:start)
  end

  def batches
    @batches ||= []
  end

  # Routes come from the app at attach, as App#start hands them over; this one declares the route the tests use.
  RoutesApp = Struct.new(:endpoints, :title) do
    def route_for(endpoint) = endpoint
  end

  def collecting(**options)
    plugin(log: false, transport: ->(batch) { batches << batch }, **options).tap do |built|
      built.attach(RoutesApp.new([["GET", "/users/:id"]], "Pedidos"))
      built.start
    end
  end

  def log_entry
    JSON.parse(@output.string.lines.last)
  end

  def test_removed_options_fail_with_the_migration_message
    %i[instrument metrics span_processor metric_reader].each do |name|
      error = assert_raises(ArgumentError) { plugin(name => nil) }

      assert_equal "telemetry: #{name} was removed in 0.27; the monitor is now built in (see the CHANGELOG)",
                   error.message
    end
  end

  def test_an_unknown_option_fails_at_boot
    error = assert_raises(ArgumentError) { plugin(bogus: 1) }

    assert_equal "telemetry: unknown option bogus", error.message
  end

  def test_a_monitor_url_without_token_fails_at_boot
    assert_raises(ArgumentError) { plugin(env: { "BOTO_MONITOR_URL" => MONITOR_URL }) }
  end

  def test_without_delivery_and_log_the_request_goes_straight_through
    telemetry = started(log: false)
    env = request_env
    seen = nil
    app = lambda do |received|
      seen = received
      [200, {}, []]
    end

    response = telemetry.call(env, app)

    assert_same env, seen
    assert_equal 200, response[0]
    assert_nil telemetry.agent
    assert_empty @output.string
  end

  def test_each_request_writes_one_log_line_without_a_trace_when_it_is_not_sampled
    telemetry = started(sample: 0, transport: ->(_batch) {})
    telemetry.call(request_env, answering)

    assert_equal "GET", log_entry["method"]
    assert_equal "pedidos", log_entry["project"]
    assert_equal "/users/42", log_entry["path"]
    assert_equal "/users/:id", log_entry["route"]
    assert_equal 200, log_entry["status"]
    refute log_entry.key?("trace_id")
  end

  def test_a_sampled_request_quotes_its_trace_and_span_ids_in_the_log
    telemetry = started(sample: 1, transport: ->(_batch) {})
    telemetry.call(request_env, answering)

    assert_match(/\A\h{32}\z/, log_entry["trace_id"])
    assert_match(/\A\h{16}\z/, log_entry["span_id"])
  end

  def test_log_false_records_without_writing_lines
    telemetry = collecting
    telemetry.call(request_env, answering)
    telemetry.agent.flush

    assert_empty @output.string
    assert_equal 1, routes_row(batches.last, route: "/users/:id", status: 200)[:count]
  end

  def test_the_series_of_each_request_reach_the_batch
    telemetry = collecting
    telemetry.call(request_env, answering)
    telemetry.call(request_env("/nowhere"), answering(404, route: nil))
    telemetry.agent.flush

    assert_equal 1, routes_row(batches.last, route: nil, status: 404)[:count]
    assert_equal 1, routes_row(batches.last, route: "/users/:id", status: 200)[:count]
  end

  def test_development_keeps_every_trace
    telemetry = collecting(env_name: "development", sample: 0)
    telemetry.call(request_env, answering)
    telemetry.agent.flush

    assert_equal "all", batches.last[:traces].first[:reason]
  end

  def test_a_plugin_without_project_dir_starts_and_collects
    built = Boto::Plugins::Telemetry.new(env_name: "production", env: Boto::Env.new({}), log: false,
                                         transport: ->(batch) { batches << batch }, output: @output)
    @plugins << built
    built.start
    built.call(request_env, answering)
    built.agent.flush

    assert_equal 1, routes_row(batches.last, route: nil, status: 200)[:count]
  end

  def test_stop_twice_is_safe
    telemetry = started(log: false, transport: ->(_batch) {})

    telemetry.stop
    assert_nil telemetry.stop
  end

  def test_a_real_app_counts_its_routes_and_the_error_of_a_raising_endpoint
    # Not started by hand: App#start attaches the routes first, then starts the plugin.
    telemetry = plugin(log: false, transport: ->(batch) { batches << batch })
    app = Boto::App.new(namespace: TelemetryFakes::Pedidos, plugins: [telemetry], env_name: "production",
                        error_output: StringIO.new)
    app.start
    rack = Rack::MockRequest.new(app)

    assert_equal 200, rack.get("/orders/42").status
    assert_equal 500, rack.get("/explode").status
    assert_equal 404, rack.get("/nowhere").status
    telemetry.agent.flush

    batch = batches.last
    assert_equal 1, routes_row(batch, route: "/orders/:id", status: 200)[:count]
    assert_equal 1, routes_row(batch, route: "/explode", status: 500)[:count]
    assert_equal 1, routes_row(batch, route: nil, status: 404)[:count]
    assert_equal ["RuntimeError"], batch[:errors].map { |group| group[:class] }
  end

  def test_http_must_be_true_or_false
    error = assert_raises(ArgumentError) { plugin(http: "yes") }

    assert_equal 'telemetry: http must be true or false, got "yes"', error.message
  end

  def test_propagate_accepts_all_none_or_a_list_of_hosts
    assert started(propagate: :none, log: false, transport: ->(_batch) {})
    assert started(propagate: %w[catalogo], log: false, transport: ->(_batch) {})
  end

  def test_propagate_rejects_other_values
    error = assert_raises(ArgumentError) { plugin(propagate: :some) }

    assert_equal "telemetry: propagate must be :all, :none or an Array of hosts, got :some", error.message
  end

  def test_http_true_by_default_installs_the_outgoing_spans_when_started
    collecting

    assert_includes Net::HTTP.ancestors, Boto::Telemetry::HttpSpans::NetHttp
  end

  # The plugins declared after the telemetry (and the endpoint's auth) get a span; the one before it does not.
  def test_plugins_inside_the_telemetry_get_a_plugin_span_and_the_ones_before_do_not
    telemetry = plugin(sample: 1, log: false, transport: ->(batch) { batches << batch })
    app = Boto::App.new(namespace: TelemetryFakes::Pedidos, env_name: "production", error_output: StringIO.new,
                        plugins: [TelemetryFakes::Health.new(env_name: "production"), telemetry,
                                  TelemetryFakes::Audit.new(env_name: "production"),
                                  TelemetryFakes::Auth.new(env_name: "production")])
    app.start

    Rack::MockRequest.new(app).get("/orders/42")
    telemetry.agent.flush

    spans = batches.last[:traces].first[:spans].select { |span| span[:kind] == "plugin" }
    assert_equal [":audit", ":auth"], spans.map { |span| span[:name] }.sort
  end

  def test_n_plus_one_is_false_or_an_integer_of_two_or_more
    assert plugin(n_plus_one: false)
    assert plugin(n_plus_one: 2)

    [1, true, "5"].each do |value|
      error = assert_raises(ArgumentError) { plugin(n_plus_one: value) }
      assert_includes error.message, "n_plus_one must be false or an Integer of 2 or more"
    end
  end

  def test_the_n_plus_one_threshold_reaches_the_agent
    @database = Sequel.sqlite.tap do |db|
      db.extend(Boto::Database::QueryHook::DatabaseExtension)
      db.create_table(:users) { primary_key :id }
    end
    telemetry = collecting(n_plus_one: 2)
    telemetry.call(request_env, lambda { |env|
      env["boto.route"] = "/users/:id"
      2.times { |id| @database[:users].where(id:).first }
      [200, {}, ["ok"]]
    })
    telemetry.agent.flush

    assert_equal [2], batches.last[:n_plus_ones].map { |group| group[:max_repeats] }
  end
end
