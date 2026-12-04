# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "json"
require "socket"

# Stand-ins for the endpoint of the gateway's own, so a request outside the prefixes shows it reached the gateway.
module GatewayPluginFakes
  module Gate
    class Own < Boto::Endpoint
      get "/own"
      def call = { own: true }
    end
  end
end

module Boto
  module Plugins
    class GatewayTest < Minitest::Test
      FakeApp = Struct.new(:services, :frontends)
      GATEWAY = ->(env) { [200, {}, ["gateway #{env["PATH_INFO"]}"]] }
      NAMESPACE = GatewayPluginFakes::Gate
      TITLE = "GatewayPluginFakes::Gate"
      MANAGEMENT_URL = "http://127.0.0.1:3900"
      MANAGEMENT_ENV = Boto::Env.new({ Boto::Gateway::Home::MANAGEMENT_URL_VARIABLE => MANAGEMENT_URL })

      def setup
        @services = { "catalogo" => echo("catalogo") }
      end

      def test_default_prefix_routes_to_the_service
        assert_equal "catalogo|/catalogo|/products/1", call_path("/catalogo/products/1")
      end

      def test_prefix_override_replaces_the_default
        gateway = attached(prefixes: { "catalogo" => "/loja" })

        assert_equal "catalogo|/loja|/products", call_path("/loja/products", gateway)
        assert_equal "gateway /catalogo/products", call_path("/catalogo/products", gateway)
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

      def test_rejects_prefixes_that_are_not_a_hash
        error = assert_raises(ArgumentError) { plugin(prefixes: "catalogo") }

        assert_match(/\Agateway: prefixes must be a Hash/, error.message)
      end

      def test_invalid_prefix_fails_at_attach
        error = assert_raises(ArgumentError) { attached(prefixes: { "catalogo" => "/" }) }

        assert_match(/\Agateway: prefix of "catalogo" cannot be "\/"/, error.message)
      end

      def test_removed_options_are_refused_at_boot
        %i[panel retention public_ingest].each do |option|
          error = assert_raises(ArgumentError) { plugin(option => true) }

          assert_match(/unknown keyword: :#{option}/, error.message)
        end
      end

      def test_app_with_gateway_plugin_routes_services_and_its_own_endpoints
        app = Boto::App.new(namespace: NAMESPACE, plugins: [plugin], env_name: "test", services: @services)
        app.start
        request = Rack::MockRequest.new(app)

        assert_equal "catalogo|/catalogo|/products/1", request.get("/catalogo/products/1").body
        assert_equal 200, request.get("/own").status
      end

      def test_root_answers_the_status_and_the_management_link_when_the_run_sets_it
        response = JSON.parse(attached(env: MANAGEMENT_ENV).call(env_for("/"), GATEWAY)[2].first)

        assert_equal({ "status" => "up", "panel" => MANAGEMENT_URL }, response)
      end

      def test_root_has_no_panel_key_without_the_management_url
        response = JSON.parse(attached(env_name: "development").call(env_for("/"), GATEWAY)[2].first)

        assert_equal({ "status" => "up" }, response)
      end

      def test_root_answers_the_same_in_production
        response = Rack::MockRequest.new(production_app).get("/")

        assert_equal 200, response.status
        assert_equal({ "status" => "up", "panel" => MANAGEMENT_URL }, JSON.parse(response.body))
      end

      def test_post_root_and_other_paths_keep_the_normal_path
        gateway = attached

        assert_equal "gateway /", gateway.call(env_for("/", method: "POST"), GATEWAY)[2].first
        assert_equal "gateway /x", call_path("/x", gateway)
      end

      def test_production_boots_without_auth_token_or_database_and_mounts_nothing
        app = production_app
        request = Rack::MockRequest.new(app)

        assert_equal 404, request.get("/catalogo/products").status
        assert_equal 200, request.get("/own").status
      end

      def test_frontend_is_mounted_under_its_name_and_proxied
        gateway = attached(frontends: { "painel" => closed_url })
        status, _headers, body = gateway.call(env_for("/painel/x"), GATEWAY)

        assert_equal 502, status
        assert_equal "frontend unavailable", JSON.parse(body.first)["error"]
      end

      def test_frontend_without_slash_redirects_keeping_the_query
        gateway = attached(frontends: { "painel" => closed_url })
        status, headers, _body = gateway.call(env_for("/painel?v=2"), GATEWAY)

        assert_equal 308, status
        assert_equal "/painel/?v=2", headers["location"]
      end

      private

      def echo(name)
        ->(env) { [200, {}, ["#{name}|#{env["SCRIPT_NAME"]}|#{env["PATH_INFO"]}"]] }
      end

      def plugin(env_name: "test", **options)
        Boto::Plugins::Gateway.new(env_name: env_name, **options)
      end

      def attached(env_name: "test", frontends: {}, **options)
        plugin(env_name: env_name, **options).tap { |gateway| gateway.attach(fake_app(frontends:)) }
      end

      def fake_app(frontends: {}) = FakeApp.new(@services, frontends)

      def production_app
        gateway = plugin(env_name: "production", env: MANAGEMENT_ENV)
        app = Boto::App.new(namespace: NAMESPACE, plugins: [gateway], env_name: "production", services: @services,
                            env: MANAGEMENT_ENV)
        app.start
        app
      end

      def call_path(path, gateway = attached)
        gateway.call(env_for(path), GATEWAY)[2].first
      end

      def env_for(path, headers = {}) = Rack::MockRequest.env_for(path, headers)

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
