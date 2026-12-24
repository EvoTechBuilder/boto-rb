# frozen_string_literal: true

require "test_helper"
require "support/telemetry_test_support"
require "json"
require "stringio"
require "fileutils"
require "tmpdir"
require "net/http"
require "boto/database"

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
    return unless @database

    Boto::Database::QueryHook.unwatch(@database)
    @database.disconnect
  end

  def plugin(env: {}, env_name: "production", **)
    built = Boto::Plugins::Telemetry.new(env_name:, project_dir: PROJECT_DIR, env: Boto::Env.new(env),
                                         output: @output, **)
    @plugins << built
    built
  end

  def started(**)
    plugin(**).tap(&:start)
  end

  def batches
    @batches ||= []
  end

  # Routes come from the app at attach, as App#start hands them over (App#route_labels): verb, route and operationId.
  FakeLabel = Struct.new(:verb, :route, :operation)
  USERS_SHOW = FakeLabel.new("GET", "/users/:id", "Pedidos::Users::Show").freeze

  RoutesApp = Struct.new(:route_labels, :title)

  # An app with the stream observer slot of the core (App#stream_observer=), as the plugin sees it.
  StreamingRoutesApp = Struct.new(:route_labels, :title, :stream_observer)

  def test_the_plugin_gives_the_app_its_stream_series_and_ships_them
    app = StreamingRoutesApp.new([USERS_SHOW], "Pedidos")
    telemetry = plugin(log: false, transport: ->(batch) { batches << batch })
    telemetry.attach(app)
    telemetry.start

    app.stream_observer.opened("/users/:id", resumed: true)
    telemetry.agent.flush

    assert_equal 1, batches.last[:streams][:open]
    assert_equal [["/users/:id", true]], batches.last[:streams][:routes].map { [it[:route], it[:resumed] == 1] }
  end

  def test_a_stream_that_fails_reaches_the_errors_of_the_batch
    app = StreamingRoutesApp.new([USERS_SHOW], "Pedidos")
    telemetry = plugin(log: false, transport: ->(batch) { batches << batch })
    telemetry.attach(app)
    telemetry.start
    error = RuntimeError.new("socket reset")
    error.set_backtrace(["#{PROJECT_DIR}/src/feed.rb:9:in 'each'"])

    app.stream_observer.failed("/users/:id", error)
    telemetry.agent.flush

    group = batches.last[:errors].first
    assert_equal ["RuntimeError", "GET", "/users/:id", nil], group.values_at(:class, :verb, :route, :trace_id)
    assert_equal "src/feed.rb:9", group[:location]
  end

  def collecting(**)
    plugin(log: false, transport: ->(batch) { batches << batch }, **).tap do |built|
      built.attach(RoutesApp.new([USERS_SHOW], "Pedidos"))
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
    assert_equal "PedidosShow", routes_row(batch, route: "/orders/:id", status: 200)[:operation]
    assert_equal 1, routes_row(batch, route: nil, status: 404)[:count]
    assert_equal ["RuntimeError"], batch[:errors].map { |group| group[:class] }
  end

  # The extension adds a raw route and a label of the web actions, which no endpoint owns.
  def extension_routes
    lambda do |builder|
      builder.raw("GET", "/raw", ->(_env) { [200, {}, ["ok"]] })
      builder.label("POST", "/_boto/web/x#y", kind: :action)
      builder.raw("POST", "/act", lambda { |env|
        env["boto.route"] = "/_boto/web/x#y"
        [200, {}, ["ok"]]
      })
    end
  end

  def test_a_real_app_counts_extension_routes_and_their_action_labels
    telemetry = plugin(log: false, transport: ->(batch) { batches << batch })
    app = Boto::App.new(namespace: TelemetryFakes::Pedidos, plugins: [telemetry], env_name: "production",
                        error_output: StringIO.new, extensions: [extension_routes])
    app.start
    rack = Rack::MockRequest.new(app)

    assert_equal 200, rack.get("/raw").status
    assert_equal 200, rack.post("/act").status
    telemetry.agent.flush

    batch = batches.last
    assert_equal 1, routes_row(batch, route: "/raw", status: 200)[:count]
    assert_equal 1, routes_row(batch, route: "/_boto/web/x#y", status: 200)[:count]
    assert_nil routes_row(batch, route: nil, status: 200)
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

    assert_includes Net::HTTP.ancestors, Boto::Telemetry::Instrumentation::HttpSpans::NetHttp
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
    @database = Boto::Orm.connect("sqlite::memory:").tap do |pool|
      Boto::Database::QueryHook.watch(pool)
      pool.execute("CREATE TABLE users (id INTEGER PRIMARY KEY)")
    end
    telemetry = collecting(n_plus_one: 2)
    telemetry.call(request_env, lambda { |env|
      env["boto.route"] = "/users/:id"
      2.times { |id| @database.select("SELECT id FROM users WHERE id = #{id}") }
      [200, {}, ["ok"]]
    })
    telemetry.agent.flush

    assert_equal [2], batches.last[:n_plus_ones].map { |group| group[:max_repeats] }
  end

  RUM_BODY = JSON.generate(v: 1, route: "/pedidos/:id", browser: "Chrome 131",
                           events: [{ t: "view" }, { t: "vital", name: "LCP", value: 1820 }])

  def rum_env(body = RUM_BODY, path: "/_boto/rum")
    request_env(path, method: "POST", headers: { "CONTENT_TYPE" => "text/plain", "HTTP_SEC_FETCH_SITE" => "same-origin",
                                                 "REMOTE_ADDR" => "127.0.0.1" })
      .merge("rack.input" => StringIO.new(body), "CONTENT_LENGTH" => body.bytesize.to_s)
  end

  def test_browser_meta_carries_the_endpoint_and_the_samples_of_the_environment
    development = plugin(env_name: "development", browser: {})
    production = plugin(browser: {})

    assert_equal({ "endpoint" => "/_boto/rum", "sample" => 1.0, "traceSample" => 0.01 },
                 JSON.parse(development.browser_meta(base: "/")))
    assert_equal({ "endpoint" => "/painel/_boto/rum", "sample" => 0.1, "traceSample" => 0.01 },
                 JSON.parse(production.browser_meta(base: "/painel/")))
  end

  def test_browser_meta_is_nil_without_browser
    assert_nil plugin.browser_meta(base: "/")
  end

  def test_invalid_browser_options_fail_at_boot
    assert_raises(ArgumentError) { plugin(browser: { sample: 2 }) }
  end

  def test_post_to_the_rum_path_is_recorded_and_answered_with_204
    telemetry = collecting(browser: { sample: 1.0 })

    status, = telemetry.call(rum_env, answering(200))
    telemetry.agent.flush

    assert_equal 204, status
    assert_equal [{ route: "/pedidos/:id", metric: "views", count: 1, sum: 0, buckets: Array.new(15, 0) }],
                 batches.last[:pages].select { |row| row[:metric] == "views" }
    assert_equal ["LCP"], batches.last[:pages].map { |row| row[:metric] }.reject { |metric| metric == "views" }
  end

  def test_the_rum_path_goes_to_the_app_without_browser
    telemetry = collecting

    status, = telemetry.call(rum_env, answering(404))

    assert_equal 404, status
  end

  def test_the_rum_path_goes_to_the_app_without_a_monitor_to_ship_to
    telemetry = plugin(browser: {}, log: false)
    telemetry.start

    status, = telemetry.call(rum_env, answering(404))

    assert_equal 404, status
  end

  def test_other_paths_and_the_request_log_are_unchanged_with_browser
    telemetry = collecting(browser: {})

    status, = telemetry.call(request_env("/users/42"), answering(200))
    telemetry.agent.flush

    assert_equal 200, status
    assert_equal 1, routes_row(batches.last, route: "/users/:id", status: 200)[:count]
  end

  def test_calls_are_kept_only_when_the_operation_is_in_the_operations_file
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "dist", ".boto"))
      File.write(File.join(dir, "dist", ".boto", "operations.json"), JSON.generate(["pedidos.ordersShow"]))
      telemetry = built_with_project(dir, browser: {})
      telemetry.start
      body = JSON.generate(v: 1, route: "/", browser: "Chrome 131",
                           events: [{ t: "call", ref: "pedidos", op: "ordersShow", status: 200, ms: 5 },
                                    { t: "call", ref: "pedidos", op: "ordersDelete", status: 200, ms: 5 }])

      telemetry.call(rum_env(body), answering(200))
      telemetry.agent.flush

      assert_equal [%w[pedidos ordersShow]], batches.last[:browser_calls].map { |row| [row[:ref], row[:operation]] }
    end
  end

  def test_the_rum_limit_uses_the_endpoint_limiter_of_the_rate_limit_plugin_when_there_is_one
    rate_limit = FakeRateLimit::RateLimit.new(env_name: "production")
    telemetry = plugin(browser: {}, transport: ->(batch) { batches << batch })
    telemetry.attach(PluginsApp.new([], "Pedidos", [rate_limit]))
    telemetry.start

    telemetry.call(rum_env, answering(200))

    assert_equal [FakeRateLimit::LIMITS], rate_limit.requested
    assert_equal [FakeRateLimit::KEY], rate_limit.checked
  end

  def test_the_rum_limit_keys_by_the_client_ip_rule_of_the_app
    rate_limit = FakeRateLimit::RateLimit.new(env_name: "production")
    rule = Boto::ClientIp.new(trusted_proxies: [FakeRateLimit::KEY])
    telemetry = plugin(browser: {}, transport: ->(batch) { batches << batch })
    telemetry.attach(PluginsApp.new([], "Pedidos", [rate_limit], rule))
    telemetry.start

    telemetry.call(rum_env.merge("HTTP_X_FORWARDED_FOR" => "203.0.113.7"), answering(200))

    assert_equal ["203.0.113.7"], rate_limit.checked
  end

  def test_the_rum_limit_does_not_trust_forwarded_for_when_the_app_trusts_no_proxy
    rate_limit = FakeRateLimit::RateLimit.new(env_name: "production")
    telemetry = plugin(browser: {}, transport: ->(batch) { batches << batch })
    telemetry.attach(PluginsApp.new([], "Pedidos", [rate_limit], Boto::ClientIp.new(trusted_proxies: [])))
    telemetry.start

    telemetry.call(rum_env.merge("HTTP_X_FORWARDED_FOR" => "203.0.113.7"), answering(200))

    assert_equal [FakeRateLimit::KEY], rate_limit.checked
  end

  def test_without_rate_limit_the_rum_limit_keys_by_the_visitor_behind_a_private_proxy
    telemetry = plugin(browser: {}, transport: ->(batch) { batches << batch })
    telemetry.start
    statuses = Array.new(61) do |index|
      env = rum_env.merge("REMOTE_ADDR" => "10.0.0.5", "HTTP_X_FORWARDED_FOR" => "203.0.113.#{index}")
      telemetry.call(env, answering(200)).first
    end

    assert_equal [204], statuses.uniq
  end

  # Stands in for the :rate_limit plugin: the telemetry uses its endpoint_limiter.
  module FakeRateLimit
    LIMITS = { limit: 60, period: 60, scope: "rum" }.freeze
    KEY = "127.0.0.1"

    class RateLimit < Boto::Plugin
      attr_reader :requested, :checked

      def initialize(env_name:)
        super
        @requested = []
        @checked = []
      end

      def endpoint_limiter(**limits)
        @requested << limits
        Limiter.new(@checked)
      end

      class Limiter
        def initialize(checked) = @checked = checked

        def check!(key) = @checked << key
      end
    end
  end

  PluginsApp = Struct.new(:route_labels, :title, :plugins, :client_ip)

  def built_with_project(dir, **)
    Boto::Plugins::Telemetry.new(env_name: "production", project_dir: dir, env: Boto::Env.new({}),
                                 output: @output, transport: ->(batch) { batches << batch }, log: false, **)
                            .tap do |built|
      @plugins << built
      built.attach(RoutesApp.new([USERS_SHOW], "Pedidos"))
    end
  end
end
