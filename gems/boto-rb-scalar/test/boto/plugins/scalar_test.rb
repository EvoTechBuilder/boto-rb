# frozen_string_literal: true

require "test_helper"
require "boto/security"
require "rack/mock"
require "stringio"

# Endpoints for each namespace the tests boot. Pass-through checks need a real route to reach.
module ScalarFakes
  # Stands in for :swagger_ui, which lives in another gem: only its name and path matter here.
  class SwaggerUi < Boto::Plugin
    scope :global

    def path = "/docs"
  end

  module Shop
    class Show < Boto::Endpoint
      get "/users/:id"
      param :id, Integer
      def call(id:) = { id: }
    end
  end

  module Conflicting
    class Reference < Boto::Endpoint
      get "/scalar"
      def call = {}
    end
  end

  module Passing
    class Scalarx < Boto::Endpoint
      get "/scalarx"
      def call = { ok: true }
    end

    class Create < Boto::Endpoint
      post "/scalar"
      def call = { ok: true }
    end
  end
end

# Two API versions, found by their V1/V2 folders; V1 is declared deprecated in the tests that need it.
module ScalarVersionFakes
  module V1
    class Lookup < Boto::Endpoint
      get "/products/:id"
      param :id, Integer
      def call(id:) = { id: }
    end
  end

  module V2
    class Lookup < Boto::Endpoint
      get "/products/:id"
      param :id, Integer
      def call(id:) = { id: }
    end
  end
end

module Boto
  module Plugins
    class ScalarTest < Minitest::Test
      CSS = "text/css; charset=utf-8"
      JS = "text/javascript; charset=utf-8"
      HTML = "text/html; charset=utf-8"
      SVG = "image/svg+xml"
      IMMUTABLE = "public, max-age=31536000, immutable"
      NO_CACHE = "no-cache"
      ASSETS_VERSION = "#{Boto::Scalar::Assets.load.version}-#{Boto::Scalar::VERSION}"
      ASSET_HEADERS = {
        "standalone.js" => [JS, IMMUTABLE],
        "boto.css" => [CSS, IMMUTABLE],
        "initializer.js" => [JS, NO_CACHE]
      }.freeze
      BASIC_AUTH = { "HTTP_AUTHORIZATION" => "Basic #{["admin:secret"].pack("m0")}" }.freeze
      MOUNT_PREFIX = "/catalogo"

      def scalar(**options)
        Boto::Plugins::Scalar.new(env_name: "production", **options)
      end

      def openapi(**options)
        Boto::Plugins::OpenAPI.new(env_name: "production", **options)
      end

      def basic_auth
        Boto::Plugins::Auth.new(env_name: "production", strategy: :basic, credentials: { "admin" => "secret" })
      end

      def app(plugins: [openapi, scalar], namespace: ScalarFakes::Shop, env_name: "production", api_versions: {})
        Boto::App.new(namespace: namespace, plugins: plugins, env_name: env_name, api_versions: api_versions,
                      error_output: StringIO.new).tap(&:start)
      end

      def versioned_app(**options)
        app(namespace: ScalarVersionFakes, api_versions: { v1: { deprecated: true } }, **options)
      end

      def get(application, path, headers = {})
        Rack::MockRequest.new(application).get(path, headers)
      end

      def initializer_config(application, script_name: "")
        JSON.parse(get(application, asset_url("initializer.js"), "SCRIPT_NAME" => script_name).body[/\{.*\}/])
      end

      def asset_url(name, base: "/scalar")
        "#{base}/assets/#{ASSETS_VERSION}/#{name}"
      end

      def test_get_serves_the_page
        res = get(app, "/scalar")
        assert_equal 200, res.status
        assert_equal HTML, res.content_type
        assert_equal NO_CACHE, res.headers["cache-control"]
        assert_includes res.body, "standalone.js"
      end

      def test_head_serves_the_page_without_body
        res = Rack::MockRequest.new(app).request("HEAD", "/scalar")
        assert_equal 200, res.status
        assert_equal HTML, res.content_type
        assert_equal "", res.body
      end

      def test_get_and_head_serve_each_asset_with_its_headers
        application = app
        ASSET_HEADERS.each do |name, (type, cache)|
          res = get(application, asset_url(name))
          assert_equal 200, res.status, name
          assert_equal type, res.content_type, name
          assert_equal cache, res.headers["cache-control"], name

          head = Rack::MockRequest.new(application).request("HEAD", asset_url(name))
          assert_equal 200, head.status, name
          assert_equal "", head.body, name
        end
      end

      def test_serves_under_a_custom_path
        application = app(plugins: [openapi, scalar(path: "/reference")])
        assert_equal 200, get(application, "/reference").status
        assert_equal 200, get(application, asset_url("boto.css", base: "/reference")).status
        assert_equal 404, get(application, "/scalar").status
      end

      def test_unknown_asset_is_not_found
        assert_equal 404, get(app, asset_url("nope.js")).status
      end

      def test_path_traversal_out_of_assets_is_not_found
        assert_equal 404, get(app, "/scalar/assets/#{ASSETS_VERSION}/../VERSION").status
      end

      def test_other_paths_and_post_pass_through_to_the_app
        application = app
        assert_equal 404, get(application, "/other").status
        assert_equal 404, Rack::MockRequest.new(application).post("/scalar").status
      end

      def test_prefix_neighbours_and_post_reach_the_endpoints
        application = app(namespace: ScalarFakes::Passing)
        assert_equal 200, get(application, "/scalarx").status
        res = Rack::MockRequest.new(application).post("/scalar")
        assert_includes res.body, "ok"
      end

      def test_page_points_at_the_openapi_path
        application = app(plugins: [openapi(path: "/spec.json"), scalar])
        assert_includes get(application, asset_url("initializer.js")).body, '"url":"/spec.json"'
      end

      def test_page_title_comes_from_the_openapi_title
        application = app(plugins: [openapi(title: "Pedidos API"), scalar])
        assert_includes get(application, "/scalar").body, "<title>Pedidos API</title>"
      end

      def test_page_title_defaults_to_the_namespace
        assert_includes get(app, "/scalar").body, "<title>ScalarFakes::Shop</title>"
      end

      def test_asset_urls_carry_the_scalar_and_gem_versions
        assert_includes get(app, "/scalar").body, "/scalar/assets/1.85.0-#{Boto::Scalar::VERSION}/boto.css"
      end

      def test_brand_assets_are_served_immutable
        application = app
        { "boto.css" => CSS, "ruby.svg" => SVG, "standalone.js" => JS }.each do |name, type|
          response = get(application, asset_url(name))
          assert_equal [200, type], [response.status, response.content_type], name
          assert_includes response.headers["cache-control"], "immutable", name
        end
      end

      def test_asset_bodies_are_built_once
        application = app
        path = asset_url("standalone.js")
        first = application.call(Rack::MockRequest.env_for(path))[2].first
        second = application.call(Rack::MockRequest.env_for(path))[2].first
        assert_same first, second
        assert_predicate first, :frozen?
      end

      def test_empty_script_name_serves_the_same_page
        application = app
        assert_equal get(application, "/scalar").body, get(application, "/scalar", "SCRIPT_NAME" => "").body
      end

      def test_script_name_prefixes_the_page_and_document_links
        application = app
        body = get(application, "/scalar", "SCRIPT_NAME" => MOUNT_PREFIX).body
        assert_includes body, %(href="#{MOUNT_PREFIX}#{asset_url("boto.css")}")
        init = get(application, asset_url("initializer.js"), "SCRIPT_NAME" => MOUNT_PREFIX).body
        assert_includes init, %("#{MOUNT_PREFIX}/openapi.json")
      end

      def test_assets_are_served_under_a_script_name
        res = get(app, asset_url("standalone.js"), "SCRIPT_NAME" => MOUNT_PREFIX)
        assert_equal [200, JS], [res.status, res.content_type]
      end

      def test_prefixed_table_is_built_once_per_prefix
        application = app
        env = -> { Rack::MockRequest.env_for("/scalar", "SCRIPT_NAME" => MOUNT_PREFIX) }
        first = application.call(env.call)[2].first
        second = application.call(env.call)[2].first
        assert_same first, second
      end

      def test_basic_auth_without_credentials_is_unauthorized
        application = app(plugins: [openapi, basic_auth, scalar])
        assert_equal 401, get(application, "/scalar").status
        assert_equal 401, get(application, asset_url("boto.css")).status
      end

      def test_basic_auth_with_credentials_is_served
        application = app(plugins: [openapi, basic_auth, scalar])
        assert_equal 200, get(application, "/scalar", BASIC_AUTH).status
        assert_equal 200, get(application, asset_url("boto.css"), BASIC_AUTH).status
      end

      def test_document_without_auth_keeps_the_page_open
        application = app(plugins: [openapi(auth: false), basic_auth, scalar])
        assert_equal 200, get(application, "/scalar").status
      end

      def test_without_openapi_fails_at_boot
        error = assert_raises(ArgumentError) { app(plugins: [scalar]) }
        assert_match(/needs plugin\.use :openapi/, error.message)
      end

      def test_bearer_document_fails_at_boot_with_a_suggestion
        bearer = Boto::Plugins::Auth.new(env_name: "production", strategy: :bearer, tokens: ["good"])
        error = assert_raises(ArgumentError) { app(plugins: [openapi, bearer, scalar]) }
        assert_match(/auth: false/, error.message)
        assert_match(/strategy: :basic/, error.message)
      end

      def test_invalid_path_fails_at_boot
        ["scalar", "/scalar/", "/"].each do |path|
          error = assert_raises(ArgumentError) { scalar(path: path) }
          assert_match(/^scalar: /, error.message, path)
        end
      end

      def test_endpoint_on_the_same_path_fails_at_boot
        error = assert_raises(ArgumentError) { app(namespace: ScalarFakes::Conflicting) }
        assert_match(/Conflicting::Reference/, error.message)
      end

      def test_another_plugin_on_the_same_path_fails_at_boot
        error = assert_raises(ArgumentError) { app(plugins: [openapi, ScalarFakes::SwaggerUi.new(env_name: "production"), scalar(path: "/docs")]) }
        assert_match(/already serves \/docs/, error.message)
      end

      def test_swagger_ui_on_its_own_path_lives_alongside
        application = app(plugins: [openapi, ScalarFakes::SwaggerUi.new(env_name: "production"), scalar])
        assert_equal 200, get(application, "/scalar").status
      end

      def test_versioned_page_lists_one_source_per_version_and_the_complete_document
        sources = initializer_config(versioned_app)["sources"]

        assert_equal %w[v2 v1 all], sources.map { |source| source["slug"] }
        assert_equal ["v2", "v1 (deprecated)", "All versions"], sources.map { |source| source["title"] }
        assert_equal [true, false, false], sources.map { |source| source["default"] }
        assert_equal ["/openapi/v2.json", "/openapi/v1.json", "/openapi.json"], sources.map { |source| source["url"] }
      end

      def test_versioned_source_urls_carry_the_script_name
        sources = initializer_config(versioned_app, script_name: MOUNT_PREFIX)["sources"]

        assert_equal ["#{MOUNT_PREFIX}/openapi/v2.json", "#{MOUNT_PREFIX}/openapi/v1.json",
                      "#{MOUNT_PREFIX}/openapi.json"], sources.map { |source| source["url"] }
      end

      def test_versioned_page_keeps_the_options_off
        config = initializer_config(versioned_app)

        assert_equal [false, "never"], [config["telemetry"], config["showToolbar"]]
        refute config.key?("url")
      end

      def test_unversioned_page_keeps_the_single_url
        config = initializer_config(app)

        assert_equal "/openapi.json", config["url"]
        refute config.key?("sources")
      end

      def test_name_resolves_to_the_plugin
        plugin = Boto::Configuration.new(env_name: "production").declare_plugin(:scalar).plugin(:scalar)
        assert_instance_of Boto::Plugins::Scalar, plugin
      end
    end
  end
end
