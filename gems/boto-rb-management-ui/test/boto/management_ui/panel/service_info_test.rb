# frozen_string_literal: true

require "test_helper"
require "stringio"
require_relative "../../../support/panel_fakes"

module PanelVersions
  module V2
    class Lookup < Boto::Endpoint
      get "/products/:id"
      param :id, Integer
      def call(id:) = { id: }
    end
  end
end

module Boto
  module ManagementUi
    class ServiceInfoTest < Minitest::Test
      def teardown = PanelFakes.stop_started

      def test_routes_show_the_version_prefix
        app = Boto::App.new(namespace: PanelVersions, env_name: "test", error_output: StringIO.new)
        routes = Panel::ServiceInfo.build("catalogo", "/catalogo", app, [])
                                   .routes.map { |route| [route.verb, route.path] }

        assert_equal [["GET", "/v2/products/:id"]], routes
      end

      def test_build_reads_name_prefix_port_and_routes
        info = Panel::ServiceInfo.build("catalogo", "/catalogo", PanelFakes.catalogo_app, [])

        assert_equal ["catalogo", "/catalogo", 4101], [info.name, info.prefix, info.port]
        routes = info.routes.map { |route| [route.verb, route.path, route.endpoint] }

        assert_equal [["GET", "/products", "PanelFakes::Catalogo::ListProducts"],
                      ["POST", "/products", "PanelFakes::Catalogo::CreateProduct"]].sort,
                     routes.sort
      end

      def test_routes_list_endpoints_and_pages_but_not_raw_routes_or_actions
        routes = Panel::ServiceInfo.routes_of(PanelFakes.page_app).map do |route|
          [route.verb, route.path, route.endpoint, route.kind]
        end

        assert_equal [["GET", "/page", "PanelFakes::Storefront::Index", :page],
                      ["GET", "/products", "PanelFakes::Catalogo::ListProducts", :endpoint],
                      ["POST", "/products", "PanelFakes::Catalogo::CreateProduct", :endpoint]].sort,
                     routes.sort
      end

      def test_fixed_port_when_port_comes_from_a_file
        assert_equal false, Panel::ServiceInfo.build("catalogo", "/catalogo", PanelFakes.catalogo_app, []).random_port
      end

      def test_random_port_when_boto_run_sets_port
        app = PanelFakes.pedidos_app(port: 61_042)

        assert Panel::ServiceInfo.build("pedidos", "/pedidos", app, []).random_port
      end

      def test_health_status_drives_ready_and_failing_predicates
        ready = Panel::ServiceInfo.build("catalogo", "/catalogo", PanelFakes.catalogo_app, [])
        failing = Panel::ServiceInfo.build("catalogo", "/catalogo", PanelFakes.catalogo_app(checks: { "db" => lambda {
          false
        } }), [])

        assert_predicate ready, :ready?
        refute_predicate ready, :failing?
        assert_predicate failing, :failing?
      end

      def test_openapi_link_has_the_prefix_and_default_path
        info = Panel::ServiceInfo.build("catalogo", "/loja", PanelFakes.catalogo_app, [])

        assert_equal "/loja/openapi.json", info.openapi
      end

      def test_swagger_link_only_when_the_plugin_is_on
        app = Boto::App.new(namespace: PanelFakes::Catalogo, plugins: [PanelFakes::SwaggerUi.new(env_name: "development")],
                            env_name: "development")

        assert_nil Panel::ServiceInfo.build("catalogo", "/catalogo", PanelFakes.catalogo_app, []).swagger
        assert_equal "/catalogo/docs", Panel::ServiceInfo.build("catalogo", "/catalogo", app, []).swagger
      end

      def test_scalar_link_only_when_the_plugin_is_on
        plugins = [PanelFakes::SwaggerUi.new(env_name: "development"), PanelFakes::Scalar.new(env_name: "development")]
        app = Boto::App.new(namespace: PanelFakes::Catalogo, plugins: plugins, env_name: "development")
        info = Panel::ServiceInfo.build("catalogo", "/catalogo", app, [])

        assert_nil Panel::ServiceInfo.build("catalogo", "/catalogo", PanelFakes.catalogo_app, []).scalar
        assert_equal ["/catalogo/docs", "/catalogo/scalar"], [info.swagger, info.scalar]
      end

      def test_env_lists_the_project_variables_without_solution_keys
        info = Panel::ServiceInfo.build("catalogo", "/catalogo", PanelFakes.catalogo_app, ["REDIS_URL"])

        assert_equal %w[PORT DATABASE_URL NOTE], info.env.map(&:name)
      end
    end
  end
end
