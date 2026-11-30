# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"

# Stand-ins for project and endpoint middlewares, plus the plugins that share the same trail.
module AppMiddlewareFakes
  module Trail
    def self.record(env, name)
      env["x.trail"] = [*env["x.trail"], name]
    end
  end

  class GlobalMark < Boto::Plugin
    scope :global

    def call(env, app)
      Trail.record(env, "global")
      app.call(env)
    end
  end

  class Logged < Boto::Plugin
    def call(env, app)
      Trail.record(env, "plugin")
      app.call(env)
    end
  end

  class Block < Boto::Plugin
    def call(_env, _app)
      Boto::Error::Forbidden.new("blocked").to_response
    end
  end

  class A < Boto::Middleware
    def call(env)
      Trail.record(env, "a")
      call_next(env)
    end
  end

  class B < Boto::Middleware
    def call(env)
      Trail.record(env, "b")
      call_next(env)
    end
  end

  class Stamp < Boto::Middleware
    def call(env)
      status, headers, body = call_next(env)
      [status, headers.merge("x-stamp" => "1", "x-inner-status" => status.to_s), body]
    end
  end

  # Stands in for :cors: a global plugin that adds a header to whatever comes back.
  class GlobalHeader < Boto::Plugin
    scope :global

    def call(env, app)
      status, headers, body = app.call(env)
      [status, headers.merge("x-global" => status.to_s), body]
    end
  end

  class EndpointHeader < Boto::Plugin
    def call(env, app)
      status, headers, body = app.call(env)
      [status, headers.merge("x-endpoint-plugin" => status.to_s), body]
    end
  end

  class GlobalRaiser < Boto::Plugin
    scope :global

    def call(_env, _app) = raise(Boto::Error::Forbidden, "no")
  end

  class Passthrough < Boto::Middleware
    def call(env) = call_next(env)
  end

  class Forbidder < Boto::Middleware
    def call(_env) = raise(Boto::Error::Forbidden, "no")
  end

  class Exploder < Boto::Middleware
    def call(_env) = raise("boom")
  end

  class Tagger < Boto::Middleware
    def configure(tag:)
      @tag = tag
    end

    def call(env)
      Trail.record(env, "tagger")
      status, headers, body = call_next(env)
      [status, headers.merge("x-tag" => @tag), body]
    end
  end

  class Peek < Boto::Middleware
    def call(env)
      status, headers, body = call_next(env)
      [status, headers.merge("x-id" => env["boto.path_params"].values.first.to_s), body]
    end
  end

  module Routes
    class Show < Boto::Endpoint
      get "/users/:id"
      param :id, Integer
      def call(id:) = { id:, trail: Trail.record(env, "endpoint") }
    end

    class Tagged < Boto::Endpoint
      get "/tagged"
      middleware Tagger, tag: "x"
      def call = { trail: Trail.record(env, "endpoint") }
    end

    class Plain < Boto::Endpoint
      get "/plain"
      def call = { trail: env["x.trail"] }
    end

    class Peeked < Boto::Endpoint
      get "/peeked/:id"
      param :id, Integer
      middleware Peek
      def call(id:) = { id: }
    end

    # 0 raises not_found, 1 raises an unexpected error, anything else answers 200.
    class Stamped < Boto::Endpoint
      get "/stamped/:id"
      param :id, Integer
      middleware Stamp

      def call(id:)
        not_found if id.zero?
        raise "boom" if id == 1

        { id: }
      end
    end
  end

  module RaisingRoutes
    class Raising < Boto::Endpoint
      get "/raising"
      middleware Forbidder
      def call = {}
    end
  end
end

module Boto
  class AppMiddlewareTest < Minitest::Test
    def setup
      @error_output = StringIO.new
    end

    def app(namespace: AppMiddlewareFakes::Routes, plugins: [], middlewares: [])
      instances = plugins.map { |klass| klass.new(env_name: "test") }
      Boto::App.new(namespace: namespace, plugins: instances, middlewares: middlewares,
                    env_name: "test", error_output: @error_output)
    end

    def get(application, path)
      Rack::MockRequest.new(application).get(path)
    end

    def json(body)
      JSON.parse(body)
    end

    def test_project_middleware_wraps_matched_routes
      res = get(app(middlewares: [[AppMiddlewareFakes::Stamp, {}]]), "/users/7")
      assert_equal 200, res.status
      assert_equal "1", res.headers["x-stamp"]
    end

    def test_project_middleware_also_wraps_unmatched_routes_and_sees_the_404
      res = get(app(middlewares: [[AppMiddlewareFakes::Stamp, {}]]), "/nope")
      assert_equal 404, res.status
      assert_equal "1", res.headers["x-stamp"]
      assert_equal "404", res.headers["x-inner-status"]
    end

    def test_project_middlewares_run_in_declared_order_before_the_endpoint
      application = app(middlewares: [[AppMiddlewareFakes::A, {}], [AppMiddlewareFakes::B, {}]])
      assert_equal %w[a b endpoint], json(get(application, "/users/7").body)["trail"]
    end

    def test_global_plugin_runs_before_project_middlewares
      application = app(plugins: [AppMiddlewareFakes::GlobalMark],
                        middlewares: [[AppMiddlewareFakes::A, {}], [AppMiddlewareFakes::B, {}]])
      assert_equal %w[global a b endpoint], json(get(application, "/users/7").body)["trail"]
    end

    def test_endpoint_middleware_runs_only_on_the_endpoint_that_declares_it
      application = app(plugins: [AppMiddlewareFakes::Logged])
      assert_equal ["plugin"], json(get(application, "/plain").body)["trail"]
      assert_equal "x", get(application, "/tagged").headers["x-tag"]
      assert_nil get(application, "/plain").headers["x-tag"]
    end

    def test_endpoint_middleware_runs_after_endpoint_plugin_and_before_endpoint
      application = app(plugins: [AppMiddlewareFakes::Logged])
      assert_equal %w[plugin tagger endpoint], json(get(application, "/tagged").body)["trail"]
    end

    def test_endpoint_plugin_that_blocks_keeps_endpoint_middleware_from_running
      res = get(app(plugins: [AppMiddlewareFakes::Block]), "/tagged")
      assert_equal 403, res.status
      assert_nil res.headers["x-tag"]
    end

    def test_endpoint_middleware_receives_its_options
      assert_equal "x", get(app, "/tagged").headers["x-tag"]
    end

    def test_endpoint_middleware_sees_path_params
      res = get(app, "/peeked/7")
      assert_equal "7", res.headers["x-id"]
    end

    def test_endpoint_middleware_receives_the_response_of_a_boto_error
      res = get(app, "/stamped/0")
      assert_equal [404, "404", "1"], [res.status, res.headers["x-inner-status"], res.headers["x-stamp"]]
      assert_equal "application/problem+json", res.headers["content-type"]
    end

    def test_endpoint_middleware_receives_the_response_of_an_invalid_param
      res = get(app, "/stamped/abc")
      assert_operator res.status, :>=, 400
      assert_equal res.status.to_s, res.headers["x-inner-status"]
    end

    def test_endpoint_middleware_receives_the_500_of_an_unexpected_error
      res = get(app, "/stamped/1")
      assert_equal [500, "500"], [res.status, res.headers["x-inner-status"]]
      assert_includes @error_output.string, "RuntimeError: boom"
    end

    def test_endpoint_plugin_receives_the_response_of_an_endpoint_error
      res = get(app(plugins: [AppMiddlewareFakes::Logged]), "/stamped/0")
      assert_equal [404, "1"], [res.status, res.headers["x-stamp"]]
    end

    def test_global_plugin_sees_the_response_of_a_boto_error_raised_by_a_project_middleware
      res = get(app(plugins: [AppMiddlewareFakes::GlobalHeader], middlewares: [[AppMiddlewareFakes::Forbidder, {}]]),
                "/users/7")
      assert_equal [403, "403"], [res.status, res.headers["x-global"]]
    end

    def test_global_plugin_sees_the_500_of_a_project_middleware_and_the_error_is_logged_once
      res = get(app(plugins: [AppMiddlewareFakes::GlobalHeader], middlewares: [[AppMiddlewareFakes::Exploder, {}]]),
                "/users/7")
      assert_equal [500, "500"], [res.status, res.headers["x-global"]]
      assert_equal 1, @error_output.string.scan("RuntimeError: boom").size
    end

    def test_outer_project_middleware_sees_the_response_of_an_inner_one_that_raises
      res = get(app(middlewares: [[AppMiddlewareFakes::Stamp, {}], [AppMiddlewareFakes::Forbidder, {}]]), "/users/7")
      assert_equal [403, "403"], [res.status, res.headers["x-inner-status"]]
    end

    def test_outer_global_plugin_sees_the_response_of_an_inner_global_plugin_that_raises
      res = get(app(plugins: [AppMiddlewareFakes::GlobalHeader, AppMiddlewareFakes::GlobalRaiser]), "/users/7")
      assert_equal [403, "403"], [res.status, res.headers["x-global"]]
    end

    def test_endpoint_plugin_sees_the_response_of_an_endpoint_middleware_that_raises
      res = get(app(namespace: AppMiddlewareFakes::RaisingRoutes, plugins: [AppMiddlewareFakes::EndpointHeader]),
                "/raising")
      assert_equal [403, "403"], [res.status, res.headers["x-endpoint-plugin"]]
    end

    def test_boto_error_in_project_middleware_renders_its_own_response
      res = get(app(middlewares: [[AppMiddlewareFakes::Forbidder, {}]]), "/users/7")
      assert_equal 403, res.status
      assert_equal "application/problem+json", res.headers["content-type"]
    end

    def test_unexpected_error_in_project_middleware_returns_500_and_logs
      res = get(app(middlewares: [[AppMiddlewareFakes::Exploder, {}]]), "/users/7")
      assert_equal 500, res.status
      assert_includes @error_output.string, "RuntimeError: boom"
    end

    def test_middleware_that_only_calls_next_keeps_the_response
      res = get(app(middlewares: [[AppMiddlewareFakes::Passthrough, {}]]), "/users/7")
      assert_equal 200, res.status
      assert_equal 7, json(res.body)["id"]
    end

    def test_app_without_middlewares_answers_as_before
      res = get(app, "/plain")
      assert_equal 200, res.status
      assert_nil json(res.body)["trail"]
    end
  end
end
