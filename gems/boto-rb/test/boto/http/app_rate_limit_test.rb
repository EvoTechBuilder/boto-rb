# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"

# Standalone plugin lookup (no :rate_limit in the project) goes through Boto::Plugins::RateLimit.
module Boto
  module Plugins; end
end

module AppRateLimitFakes
  RETRY_AFTER = 30

  # Counts per key, as text like the real store does, and raises TooManyRequests past the limit.
  class Limiter
    def initialize(limit)
      @limit = limit
      @counts = Hash.new(0)
    end

    def check!(key)
      @counts[key.to_s] += 1
      raise Boto::Error::TooManyRequests.new(RETRY_AFTER) if @counts[key.to_s] > @limit
    end
  end

  # Stands in for :rate_limit: each endpoint gets its own in-memory Limiter.
  class RateLimit < Boto::Plugin
    scope :endpoint

    def call(env, app) = app.call(env)

    def endpoint_limiter(limit:, period:, scope:)
      Limiter.new(limit)
    end

    private

    def configure(**) = nil
  end

  # Stands in for :auth: an X-User header becomes the principal.
  class Auth < Boto::Plugin
    def call(env, app)
      user = env["HTTP_X_USER"]
      env["boto.principal"] = user if user
      app.call(env)
    end
  end

  class LoginSchema < Boto::Schema
    field :email, String
  end

  module Shop
    class Order < Boto::Endpoint
      get "/orders/:id"
      param :id, Integer
      rate_limit limit: 2, period: 60, key: :id

      def call(id:) = { id: id }
    end

    class Login < Boto::Endpoint
      post "/login"
      body LoginSchema
      rate_limit limit: 1, period: 60, key: :email

      def call(body:) = { email: body.email }
    end

    class Search < Boto::Endpoint
      get "/search"
      param :q, String, required: false
      rate_limit limit: 1, period: 60, key: ->(args) { args[:q] }

      def call(**) = { ok: true }
    end

    class Admin < Boto::Endpoint
      get "/admin"
      authorize { |user| user == "admin" }
      rate_limit limit: 1, period: 60, key: ->(_args) { "admin" }

      def call = { ok: true }
    end

    class Open < Boto::Endpoint
      get "/open"

      def call = { ok: true }
    end
  end
end

class Boto::AppRateLimitTest < Minitest::Test
  def setup
    Boto::Plugins.const_set(:RateLimit, AppRateLimitFakes::RateLimit)
    @rate = AppRateLimitFakes::RateLimit.new(env_name: "production")
    @auth = AppRateLimitFakes::Auth.new(env_name: "production")
    @mock = Rack::MockRequest.new(build_app([@auth, @rate]))
  end

  def teardown
    Boto::Plugins.send(:remove_const, :RateLimit)
  end

  def test_call_past_the_limit_answers_429_with_retry_after
    2.times { assert_equal 200, @mock.get("/orders/1").status }
    response = @mock.get("/orders/1")

    assert_equal 429, response.status
    assert_equal AppRateLimitFakes::RETRY_AFTER.to_s, response.headers["retry-after"]
  end

  def test_another_key_still_passes
    2.times { @mock.get("/orders/1") }

    assert_equal 200, @mock.get("/orders/2").status
  end

  def test_symbol_key_reads_the_body_field
    assert_equal 200, post_login("a@example.com").status
    assert_equal 429, post_login("a@example.com").status
    assert_equal 200, post_login("b@example.com").status
  end

  def test_callable_key_receives_the_args_and_empty_keys_share_one_counter
    assert_equal 200, @mock.get("/search?q=ruby").status
    assert_equal 429, @mock.get("/search?q=ruby").status
    assert_equal 200, @mock.get("/search").status
    assert_equal 429, @mock.get("/search?q=").status
  end

  def test_denied_call_still_uses_the_limit
    assert_equal 403, @mock.get("/admin", "HTTP_X_USER" => "guest").status
    assert_equal 429, @mock.get("/admin", "HTTP_X_USER" => "guest").status
  end

  def test_without_project_plugin_the_endpoint_gets_its_own_limiter
    mock = Rack::MockRequest.new(build_app([@auth]))

    2.times { assert_equal 200, mock.get("/orders/1").status }
    assert_equal 429, mock.get("/orders/1").status
  end

  def test_endpoint_without_rate_limit_is_unchanged
    3.times { assert_equal 200, @mock.get("/open").status }
  end

  def test_openapi_lists_429_only_for_endpoints_with_rate_limit
    limited = Boto::OpenAPI::Operation.new(AppRateLimitFakes::Shop::Order.compile!).to_h
    open = Boto::OpenAPI::Operation.new(AppRateLimitFakes::Shop::Open.compile!).to_h

    assert_includes limited["responses"], "429"
    refute_includes open["responses"], "429"
  end

  private

  def post_login(email)
    @mock.post("/login", input: JSON.generate(email: email), "CONTENT_TYPE" => "application/json")
  end

  def build_app(plugins)
    Boto::App.new(namespace: AppRateLimitFakes::Shop, plugins: plugins, env_name: "production",
                  error_output: StringIO.new)
  end
end
