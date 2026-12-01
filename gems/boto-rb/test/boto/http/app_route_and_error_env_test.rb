# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"

# Endpoints and stand-ins that make the app record boto.route and boto.error in the env.
module AppTelemetryKeysFakes
  class Raiser < Boto::Middleware
    def call(_env) = raise("middleware kaboom")
  end

  class ProjectRaiser < Boto::Middleware
    def call(_env) = raise("project middleware kaboom")
  end

  class GlobalExplode < Boto::Plugin
    scope :global

    def call(_env, _app) = raise("global plugin kaboom")
  end

  class EndpointExplode < Boto::Plugin
    def call(_env, _app) = raise("endpoint plugin kaboom")
  end

  class Deny < Boto::Plugin
    def call(_env, _app) = raise(Boto::Error::Forbidden, "denied")
  end

  module Routes
    class Show < Boto::Endpoint
      get "/users/:id"
      param :id, Integer
      def call(id:) = { id: }
    end

    class Missing < Boto::Endpoint
      get "/missing/:id"
      param :id, Integer
      def call(id:) = not_found
    end

    class Boom < Boto::Endpoint
      get "/boom"
      def call = raise("kaboom")
    end

    class Guarded < Boto::Endpoint
      get "/guarded"
      def call = { guarded: true }
    end

    module V1
      class Show < Boto::Endpoint
        get "/users/:id"
        param :id, Integer
        def call(id:) = { id:, version: 1 }
      end
    end
  end

  module Middlewared
    class Explode < Boto::Endpoint
      get "/middlewared"
      middleware Raiser
      def call = { ok: true }
    end
  end
end

module Boto
  class AppRouteAndErrorEnvTest < Minitest::Test
    def setup
      @error_output = StringIO.new
    end

    def app(namespace: AppTelemetryKeysFakes::Routes, plugins: [], middlewares: [])
      Boto::App.new(namespace: namespace, plugins: plugins, middlewares: middlewares,
                    env_name: "production", error_output: @error_output)
    end

    # Returns the status and the env the app wrote into, so the tests can read boto.route and boto.error.
    def call(application, path, method: "GET")
      env = Rack::MockRequest.env_for(path, method: method)
      [application.call(env)[0], env]
    end

    def test_route_is_the_declared_template_not_the_path_with_the_id
      status, env = call(app, "/users/7")

      assert_equal 200, status
      assert_equal "/users/:id", env["boto.route"]
      refute env.key?("boto.error")
    end

    def test_versioned_endpoint_records_the_route_with_its_version_prefix
      _status, env = call(app, "/v1/users/7")

      assert_equal "/v1/users/:id", env["boto.route"]
    end

    def test_not_found_does_not_record_the_route
      status, env = call(app, "/nowhere")

      assert_equal 404, status
      refute env.key?("boto.route")
    end

    def test_method_not_allowed_does_not_record_the_route
      status, env = call(app, "/users/7", method: "POST")

      assert_equal 405, status
      refute env.key?("boto.route")
    end

    def test_endpoint_that_raises_answers_500_and_records_the_error
      status, env = call(app, "/boom")

      assert_equal 500, status
      assert_instance_of RuntimeError, env["boto.error"]
      assert_equal "kaboom", env["boto.error"].message
      assert_equal "/boom", env["boto.route"]
    end

    def test_boto_error_from_endpoint_does_not_record_the_error
      status, env = call(app, "/missing/3")

      assert_equal 404, status
      assert_equal "/missing/:id", env["boto.route"]
      refute env.key?("boto.error")
    end

    def test_endpoint_middleware_that_raises_records_the_error_and_the_route
      status, env = call(app(namespace: AppTelemetryKeysFakes::Middlewared), "/middlewared")

      assert_equal 500, status
      assert_equal "middleware kaboom", env["boto.error"].message
      assert_equal "/middlewared", env["boto.route"]
    end

    def test_project_middleware_that_raises_records_the_error
      status, env = call(app(middlewares: [[AppTelemetryKeysFakes::ProjectRaiser, {}]]), "/guarded")

      assert_equal 500, status
      assert_equal "project middleware kaboom", env["boto.error"].message
    end

    def test_endpoint_plugin_that_raises_records_the_error_and_the_route
      plugin = AppTelemetryKeysFakes::EndpointExplode.new(env_name: "production")
      status, env = call(app(plugins: [plugin]), "/guarded")

      assert_equal 500, status
      assert_equal "endpoint plugin kaboom", env["boto.error"].message
      assert_equal "/guarded", env["boto.route"]
    end

    def test_global_plugin_that_raises_records_the_error_without_a_route
      plugin = AppTelemetryKeysFakes::GlobalExplode.new(env_name: "production")
      status, env = call(app(plugins: [plugin]), "/users/7")

      assert_equal 500, status
      assert_equal "global plugin kaboom", env["boto.error"].message
      refute env.key?("boto.route")
    end

    def test_boto_error_from_endpoint_plugin_does_not_record_the_error
      plugin = AppTelemetryKeysFakes::Deny.new(env_name: "production")
      status, env = call(app(plugins: [plugin]), "/guarded")

      assert_equal 403, status
      refute env.key?("boto.error")
    end

    def test_route_is_recorded_before_an_endpoint_plugin_answers
      plugin = AppTelemetryKeysFakes::Deny.new(env_name: "production")
      _status, env = call(app(plugins: [plugin]), "/users/7")

      assert_equal "/users/:id", env["boto.route"]
    end
  end
end
