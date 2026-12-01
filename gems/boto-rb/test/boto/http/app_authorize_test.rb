# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"

module AppAuthorizeFakes
  # Stands in for :auth: a request with X-User gets that principal; without the header there is none.
  class Auth < Boto::Plugin
    def call(env, app)
      user = env["HTTP_X_USER"]
      env["boto.principal"] = user if user
      app.call(env)
    end
  end

  module Orders
    class Open < Boto::Endpoint
      get "/open"

      def call = { ok: true }
    end

    class Admin < Boto::Endpoint
      get "/admin"
      authorize { |user| user == "admin" }

      def call = { ok: true }
    end

    class Owned < Boto::Endpoint
      get "/orders/:id"
      param :id, Integer
      authorize { |user, id:| user == "owner-#{id}" }

      def call(id:) = { id: id }
    end

    class Expired < Boto::Endpoint
      get "/expired"
      authorize { |_user| true }

      def call = unauthorized("token expired")
    end
  end

  module Unguarded
    class Admin < Boto::Endpoint
      get "/admin"
      authorize { |user| user == "admin" }
    end
  end
end

class Boto::AppAuthorizeTest < Minitest::Test
  def setup
    @auth = AppAuthorizeFakes::Auth.new(env_name: "production")
    @app = build_app(AppAuthorizeFakes::Orders, [@auth])
    @mock = Rack::MockRequest.new(@app)
  end

  def test_authorize_block_returning_true_lets_the_call_run
    response = @mock.get("/admin", "HTTP_X_USER" => "admin")

    assert_equal 200, response.status
    assert_equal({ "ok" => true }, JSON.parse(response.body))
  end

  def test_authorize_block_returning_false_answers_403_as_json
    response = @mock.get("/admin", "HTTP_X_USER" => "guest")

    assert_equal 403, response.status
    assert_equal "Forbidden", JSON.parse(response.body)["title"]
    assert_includes response.content_type, "json"
  end

  def test_block_receives_the_declared_keywords
    assert_equal 200, @mock.get("/orders/7", "HTTP_X_USER" => "owner-7").status
    assert_equal 403, @mock.get("/orders/8", "HTTP_X_USER" => "owner-7").status
  end

  def test_missing_principal_answers_401
    assert_equal 401, @mock.get("/admin").status
  end

  def test_endpoint_without_authorize_is_unchanged
    assert_equal 200, @mock.get("/open").status
    assert_equal 200, @mock.get("/open", "HTTP_X_USER" => "guest").status
  end

  def test_unauthorized_inside_call_answers_401
    response = @mock.get("/expired", "HTTP_X_USER" => "someone")

    assert_equal 401, response.status
    assert_equal "token expired", JSON.parse(response.body)["detail"]
  end

  def test_authorize_without_auth_plugin_is_a_boot_error
    error = assert_raises(Boto::App::BootError) { build_app(AppAuthorizeFakes::Unguarded, []) }
    assert_equal "AppAuthorizeFakes::Unguarded::Admin: authorize needs the :auth plugin", error.message
  end

  def test_openapi_lists_403_only_for_endpoints_with_authorize
    admin = Boto::OpenAPI::Operation.new(AppAuthorizeFakes::Orders::Admin.compile!).to_h
    open = Boto::OpenAPI::Operation.new(AppAuthorizeFakes::Orders::Open.compile!).to_h

    assert_includes admin["responses"], "403"
    refute_includes open["responses"], "403"
  end

  private

  def build_app(namespace, plugins)
    Boto::App.new(namespace: namespace, plugins: plugins, env_name: "production", error_output: StringIO.new)
  end
end
