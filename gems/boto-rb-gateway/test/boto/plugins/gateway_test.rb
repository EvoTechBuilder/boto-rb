# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "json"
require "socket"
require "sequel"
require "boto/database"
require "boto/telemetry/delivery/in_process"
require "cgi/escape"
require_relative "../../support/batch_fixture"
require_relative "../../support/canned_server"

# Stand-ins for the :auth and :database plugins, plus an endpoint of the gateway's own.
module GatewayPluginFakes
  module Gate
    class Own < Boto::Endpoint
      get "/own"
      def call = { own: true }
    end
  end

  # Only its name matters to the gateway: it passes the request on when the header is set.
  class Guard < Boto::Plugin
    scope :endpoint

    def self.plugin_name = :auth

    def call(env, app)
      env["HTTP_X_PANEL"] ? app.call(env) : [401, {}, ["unauthorized"]]
    end
  end

  class Store < Boto::Plugin
    scope :global

    def self.plugin_name = :database
  end
end

module Boto
  module Plugins
    class GatewayTest < Minitest::Test
      FakeApp = Struct.new(:services, :plugins, :title, :frontends)
      GATEWAY = ->(env) { [200, {}, ["gateway #{env["PATH_INFO"]}"]] }
      TITLE = "GatewayPluginFakes::Gate"
      NAMESPACE = GatewayPluginFakes::Gate
      TOKEN = "monitor-token"
      TOKEN_ENV = Boto::Env.new({ Boto::ManagementUi::MonitorSetup::TOKEN_VARIABLE => TOKEN })
      HTML = "<!doctype html><html><head><title>painel</title></head><body></body></html>"
      RUM_BODY = JSON.generate(v: 1, route: "/pedidos/:id", browser: "Chrome 131", events: [{ t: "view" }])

      def setup
        @services = { "catalogo" => echo("catalogo") }
        @plugins = []
        @started = []
        @servers = []
      end

      def teardown
        @started.each(&:stop)
        @servers.each(&:close)
        Boto::Database::Connections.unregister(NAMESPACE)
      end

      def test_default_prefix_routes_to_the_service
        assert_equal "catalogo|/catalogo|/products/1", call_path("/catalogo/products/1")
      end

      def test_prefix_override_replaces_the_default
        gateway = attached(prefixes: { "catalogo" => "/loja" })

        assert_equal "catalogo|/loja|/products", call_path("/loja/products", gateway)
        assert_equal "gateway /catalogo/products", call_path("/catalogo/products", gateway)
      end

      def test_service_receives_script_name_and_path_info_without_the_prefix
        assert_equal "catalogo|/catalogo|/products/1", call_path("/catalogo/products/1")
      end

      def test_prefix_alone_reaches_the_service_with_an_empty_path_info
        assert_equal "catalogo|/catalogo|", call_path("/catalogo")
      end

      def test_segment_boundary_keeps_similar_paths_on_the_gateway
        assert_equal "gateway /catalogox", call_path("/catalogox")
      end

      def test_path_without_prefix_goes_to_the_gateway
        assert_equal "gateway /own", call_path("/own")
      end

      def test_restores_the_env_after_the_call
        env = Rack::MockRequest.env_for("/catalogo/products/1")
        before = env.dup

        attached.call(env, GATEWAY)

        assert_equal before, env
      end

      def test_panel_defaults_to_development_and_production
        assert plugin(env_name: "development").panel?
        assert plugin(env_name: "production").panel?
        refute plugin(env_name: "test").panel?
      end

      def test_explicit_panel_option_wins
        refute plugin(env_name: "development", panel: false).panel?
        assert plugin(env_name: "test", panel: true).panel?
      end

      def test_rejects_prefixes_that_are_not_a_hash
        error = assert_raises(ArgumentError) { plugin(prefixes: "catalogo") }

        assert_match(/\Agateway: prefixes must be a Hash/, error.message)
      end

      def test_rejects_panel_that_is_not_a_boolean
        error = assert_raises(ArgumentError) { plugin(panel: "yes") }

        assert_equal "gateway: panel must be true, false or nil, got \"yes\"", error.message
      end

      def test_rejects_public_ingest_that_is_not_a_boolean
        error = assert_raises(ArgumentError) { plugin(public_ingest: nil) }

        assert_equal "gateway: public_ingest must be true or false, got nil", error.message
      end

      def test_invalid_prefix_fails_at_attach
        error = assert_raises(ArgumentError) { attached(prefixes: { "catalogo" => "/" }) }

        assert_match(/\Agateway: prefix of "catalogo" cannot be "\/"/, error.message)
      end

      def test_rejects_retention_that_is_not_positive_integers
        [{ metrics: 0 }, { traces: "3" }, { days: 2 }, "7"].each do |retention|
          assert_raises(ArgumentError) { plugin(retention:) }
        end
      end

      def test_app_with_gateway_plugin_routes_services_and_its_own_endpoints
        app = Boto::App.new(namespace: GatewayPluginFakes::Gate, plugins: [plugin], env_name: "test",
                            services: @services)
        app.start
        request = Rack::MockRequest.new(app)

        assert_equal "catalogo|/catalogo|/products/1", request.get("/catalogo/products/1").body
        assert_equal 200, request.get("/own").status
      end

      def test_root_answers_the_status_and_the_panel_in_development
        response = JSON.parse(attached(env_name: "development").call(env_for("/"), GATEWAY)[2].first)

        assert_equal({ "status" => "up", "panel" => "http://example.org/_boto" }, response)
      end

      def test_root_answers_in_production_with_the_panel
        response = Rack::MockRequest.new(production_app).get("/")

        assert_equal 200, response.status
        assert_equal "http://example.org/_boto", JSON.parse(response.body)["panel"]
      end

      def test_root_has_no_panel_key_when_the_panel_is_off
        response = JSON.parse(attached(env_name: "test").call(env_for("/"), GATEWAY)[2].first)

        assert_equal({ "status" => "up" }, response)
      end

      def test_root_panel_link_uses_the_forwarded_https_scheme
        env = env_for("/", "HTTP_X_FORWARDED_PROTO" => "https", "HTTP_HOST" => "example.org")
        response = JSON.parse(attached(env_name: "development").call(env, GATEWAY)[2].first)

        assert_equal "https://example.org/_boto", response["panel"]
      end

      def test_post_root_and_other_paths_keep_the_normal_path
        gateway = attached(env_name: "development")

        assert_equal "gateway /", gateway.call(env_for("/", method: "POST"), GATEWAY)[2].first
        assert_equal "gateway /x", call_path("/x", gateway)
      end

      def test_frontend_is_mounted_under_its_name_and_proxied
        gateway = attached_with_frontends("painel" => closed_url)
        status, _headers, body = gateway.call(env_for("/painel/x"), GATEWAY)

        assert_equal 502, status
        assert_equal "frontend unavailable", JSON.parse(body.first)["error"]
      end

      def test_frontend_without_slash_redirects_keeping_the_query
        gateway = attached_with_frontends("painel" => closed_url)
        status, headers, _body = gateway.call(env_for("/painel?v=2"), GATEWAY)

        assert_equal 308, status
        assert_equal "/painel/?v=2", headers["location"]
      end

      def test_production_needs_the_auth_plugin
        error = assert_raises(ArgumentError) { production(plugins: [database]) }

        assert_equal Boto::ManagementUi::MonitorSetup::AUTH_MESSAGE, error.message
      end

      def test_production_needs_the_monitor_token
        error = assert_raises(ArgumentError) { production(env: Boto::Env.new({})) }

        assert_equal Boto::ManagementUi::MonitorSetup::TOKEN_MESSAGE, error.message
      end

      def test_production_needs_the_database_plugin
        error = assert_raises(ArgumentError) { production(plugins: [auth]) }

        assert_equal Boto::ManagementUi::MonitorSetup::DATABASE_MESSAGE, error.message
      end

      def test_production_store_waits_for_the_database_to_be_open
        gateway = production

        gateway.start
        assert_raises(Boto::Database::MissingDatabaseError) { gateway.monitor_store }
      end

      def test_production_serves_no_services_but_the_panel_and_the_ingest
        app = production_app
        request = Rack::MockRequest.new(app)

        assert_equal 404, request.get("/catalogo/products").status
        assert_equal 401, request.get("/_boto").status
        assert_equal 200, request.get("/_boto", "HTTP_X_PANEL" => "1").status
      end

      def test_production_guards_the_monitor_json_and_script_like_the_panel
        request = Rack::MockRequest.new(production_app)

        assert_equal 401, request.get("/_boto/monitor/services.json").status
        assert_equal 401, request.get("/_boto/monitor.js").status
        response = request.get("/_boto/monitor/services.json", "HTTP_X_PANEL" => "1")

        assert_equal 200, response.status
        assert_equal [], JSON.parse(response.body)["services"]
      end

      def test_production_ingest_with_the_token_stores_the_batch
        app = production_app
        response = Rack::MockRequest.new(app).post("/_boto/ingest", input: JSON.generate(batch),
                                                                    "HTTP_AUTHORIZATION" => "Bearer #{TOKEN}")

        assert_equal 202, response.status
        assert_equal ["pedidos"], gateway_of(app).monitor_store.services
      end

      def test_production_ingest_refuses_a_wrong_token
        response = Rack::MockRequest.new(production_app).post("/_boto/ingest", input: JSON.generate(batch),
                                                                               "HTTP_AUTHORIZATION" => "Bearer nope")

        assert_equal 401, response.status
      end

      def test_production_opens_the_store_and_starts_the_retention_on_first_use
        gateway = production_started(retention: { metrics: 2 })

        assert_nil gateway.retention
        assert_instance_of Boto::ManagementUi::Monitor::SqlStore, gateway.monitor_store
        refute_nil gateway.retention
        gateway.stop
      end

      def test_development_uses_the_memory_store
        gateway = started(env_name: "development")

        assert_instance_of Boto::ManagementUi::Monitor::MemoryStore, gateway.monitor_store
      end

      def test_development_registers_the_in_process_receiver_until_stop
        gateway = started(env_name: "development")

        refute_nil Boto::Telemetry::Delivery::InProcess.receiver

        gateway.stop
        assert_nil Boto::Telemetry::Delivery::InProcess.receiver
      end

      def test_development_receives_batches_handed_over_in_process
        gateway = started(env_name: "development")

        Boto::Telemetry::Delivery::InProcess.deliver(batch, received_at: Time.now)

        assert_equal ["pedidos"], gateway.monitor_store.services
      end

      def test_test_env_keeps_the_memory_store_and_no_in_process_receiver
        gateway = started(env_name: "test")

        assert_instance_of Boto::ManagementUi::Monitor::MemoryStore, gateway.monitor_store
        assert_nil Boto::Telemetry::Delivery::InProcess.receiver
      end

      def test_development_takes_the_beacon_of_a_frontend_before_its_proxy
        vite = vite_server
        gateway = dev_with_frontends("painel" => vite.url)
        start(gateway)

        assert_equal 204, gateway.call(rum_env, GATEWAY)[0]
        assert_empty vite.requests
        gateway.browsers.fetch("painel").flush
        pages = Boto::ManagementUi::Monitor::Queries.new(store: gateway.monitor_store).pages(service: "painel", period: "1h")
        assert_equal [1, "/pedidos/:id"], [pages["routes"].first["views"], pages["routes"].first["route"]]
      end

      def test_development_puts_the_browser_meta_in_the_frontend_html
        gateway = dev_with_frontends("painel" => vite_server(html: true).url)
        html = gateway.call(env_for("/painel/"), GATEWAY)[2].first
        meta = JSON.generate(endpoint: "/painel/_boto/rum", sample: 1.0, traceSample: 0.01)

        tag = %(<meta name="boto-telemetry" content="#{CGI.escapeHTML(meta)}">)

        assert_includes html, "<title>painel</title>#{tag}</head>"
      end

      def test_without_the_telemetry_gem_the_beacon_and_the_html_reach_the_frontend
        vite = vite_server(html: true)
        gateway = dev_with_frontends("painel" => vite.url) do |plugin|
          plugin.define_singleton_method(:telemetry?) { false }
        end

        assert_empty gateway.browsers
        assert_equal 200, gateway.call(rum_env, GATEWAY)[0]
        assert_equal [%w[POST /painel/_boto/rum]], vite.requests
        assert_equal HTML, gateway.call(env_for("/painel/"), GATEWAY)[2].first
      end

      private

      # The block sees the plugin before attach, so a test can change its checks for this one instance.
      def dev_with_frontends(frontends)
        plugin(env_name: "development").tap do |gateway|
          yield gateway if block_given?
          gateway.attach(fake_app(frontends:))
        end
      end

      def vite_server(html: false)
        server = html ? CannedServer.new(body: HTML, content_type: "text/html") : CannedServer.new
        @servers << server
        server
      end

      def rum_env
        env_for("/painel/_boto/rum", method: "POST", input: RUM_BODY, "CONTENT_TYPE" => "text/plain",
                                     "HTTP_SEC_FETCH_SITE" => "same-origin")
      end

      def echo(name)
        ->(env) { [200, {}, ["#{name}|#{env["SCRIPT_NAME"]}|#{env["PATH_INFO"]}"]] }
      end

      def batch = Boto::ManagementUi::Monitor::BatchFixture.batch

      def auth = GatewayPluginFakes::Guard.new(env_name: "production")

      def database = GatewayPluginFakes::Store.new(env_name: "production")

      def plugin(env_name: "test", **options)
        Boto::Plugins::Gateway.new(env_name: env_name, **options)
      end

      def attached(env_name: "test", **options)
        plugin(env_name: env_name, **options).tap { |gateway| gateway.attach(fake_app) }
      end

      def fake_app(plugins: @plugins, frontends: {})
        FakeApp.new(@services, plugins, TITLE, frontends)
      end

      def production(plugins: [auth, database], env: TOKEN_ENV, **options)
        plugin(env_name: "production", env: env, **options).tap { |gateway| gateway.attach(fake_app(plugins:)) }
      end

      def production_started(**options)
        register_database
        production(**options).tap { |gateway| start(gateway) }
      end

      def started(env_name:)
        attached(env_name: env_name).tap { |gateway| start(gateway) }
      end

      def start(gateway)
        gateway.start
        @started << gateway
      end

      # The production app is a real Boto::App, so the boot checks and the request stack run as they do in a project.
      def production_app
        register_database
        gateway = Boto::Plugins::Gateway.new(env_name: "production", env: TOKEN_ENV)
        app = Boto::App.new(namespace: NAMESPACE, plugins: [auth, database, gateway], env_name: "production",
                            services: @services, env: TOKEN_ENV)
        app.start
        @started << app
        app
      end

      def gateway_of(app) = app.plugins.find { _1.is_a?(Boto::Plugins::Gateway) }

      def register_database
        Boto::Database::Connections.register(NAMESPACE, Sequel.sqlite)
      end

      def call_path(path, gateway = attached)
        response = gateway.call(env_for(path), GATEWAY)
        response[2].first
      end

      def env_for(path, headers = {}) = Rack::MockRequest.env_for(path, headers)

      def attached_with_frontends(frontends)
        plugin.tap { |gateway| gateway.attach(fake_app(frontends: frontends)) }
      end

      # A port that was just free: nothing listens there, so the proxy answers 502 without leaving the machine.
      def closed_url
        server = TCPServer.new("127.0.0.1", 0)
        port = server.addr[1]
        server.close
        "http://127.0.0.1:#{port}"
      end
    end
  end
end
