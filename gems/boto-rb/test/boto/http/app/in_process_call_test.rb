# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"

module InProcessFakes
  # Stands in for :auth: a request with X-User gets that principal.
  class Auth < Boto::Plugin
    def call(env, app)
      user = env["HTTP_X_USER"]
      env["boto.principal"] = user if user
      app.call(env)
    end

    # authenticate passes its strategy and options here; the stand-in ignores them.
    private

    def configure(**) = nil
  end

  # A real :auth refuses a request without credentials: 401 with a challenge, the stack never reached.
  class StrictAuth < Boto::Plugin
    CHALLENGE = { "www-authenticate" => "Bearer" }.freeze

    def self.plugin_name = :auth

    def call(env, app)
      user = env["HTTP_X_USER"]
      return Boto::Problem.response(401, headers: CHALLENGE) unless user

      env["boto.principal"] = user
      app.call(env)
    end

    private

    def configure(**) = nil
  end

  # Counts per key and raises TooManyRequests past the limit. Passed as the project plugin, so the endpoint does not
  # fall back to the standalone :rate_limit lookup (which other tests may or may not have loaded).
  class RateLimit < Boto::Plugin
    RETRY_AFTER = 30

    def call(env, app) = app.call(env)

    def endpoint_limiter(limit:, period:, scope:) = Limiter.new(limit)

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
  end
end

module InProcessShop
  class UserSchema < Boto::Schema
    field :id, Integer
    field :name, String
  end

  class ItemSchema < Boto::Schema
    field :sku, String
  end

  class OrderSchema < Boto::Schema
    field :name, String
  end

  class TickSchema < Boto::Schema
    field :n, Integer
  end

  module Users
    class Show < Boto::Endpoint
      get "/users/:id"
      param :id, Integer
      returns UserSchema

      # secret is not in the schema, so the serialized return must leave it out.
      def call(id:) = { id: id, name: "Ana", secret: "x" }
    end
  end

  module Items
    class Index < Boto::Endpoint
      get "/items"
      returns [ItemSchema]

      def call = [{ sku: "a" }, { sku: "b" }]
    end
  end

  module Orders
    class Create < Boto::Endpoint
      post "/orders"
      body OrderSchema

      def call(body:) = { name: body.name }
    end
  end

  module Ping
    class Show < Boto::Endpoint
      get "/ping"

      def call = { ok: true }
    end
  end

  module Quiet
    class Show < Boto::Endpoint
      get "/quiet"

      def call = nil
    end
  end

  module Vault
    class Show < Boto::Endpoint
      get "/vault/:id"
      param :id, Integer
      authorize { |user, id:| user == "owner-#{id}" }

      def call(id:) = { id: id }
    end
  end

  module Throttled
    class Show < Boto::Endpoint
      get "/throttled/:id"
      param :id, Integer
      rate_limit limit: 1, period: 60, key: :id

      def call(id:) = { id: id }
    end
  end

  module Missing
    class Show < Boto::Endpoint
      get "/missing"

      def call = Boto::Operation::Result.failure(:not_found, "no such order")
    end
  end

  module Live
    class Stream < Boto::Endpoint
      get "/live"
      events tick: TickSchema

      def call = stream { |events| events.close }
    end
  end

  module Jar
    class Hint < Boto::Endpoint
      get "/hint"
      sets_cookie :hint

      def call
        set_cookie(:hint, "on")
        { ok: true }
      end
    end
  end

  module Go
    class Show < Boto::Endpoint
      get "/go"
      redirects

      def call = redirect_to("/after")
    end

    # The schema of returns must not touch the redirect: it is not a user.
    class Page < Boto::Endpoint
      get "/go/page"
      redirects
      returns UserSchema

      def call = redirect_to("/after", status: 302)
    end
  end
end

# Declared outside every namespace the apps discover, so the app never registers it.
class InProcessNotRouted < Boto::Endpoint
  get "/not-routed"

  def call = { ok: true }
end

# Auth endpoints live apart: skip :auth needs the :auth plugin enabled, and the other shop does not have it.
module InProcessAuthShop
  module Auth
    class Secure < Boto::Endpoint
      get "/secure"
      authenticate :bearer, tokens: %w[secret-token]

      def call = { ok: true }
    end

    class Open < Boto::Endpoint
      get "/open"

      def call = { ok: true }
    end

    class Public < Boto::Endpoint
      get "/public"
      skip :auth

      def call = { ok: true }
    end
  end
end

# The config looks up :auth under Boto::Plugins when an endpoint declares authenticate: the stand-in is attached per test.
module Boto
  module Plugins; end
end

class Boto::App::InProcessCallTest < Minitest::Test
  def setup
    super
    Boto::Plugins.const_set(:Auth, InProcessFakes::Auth)
  end

  def teardown
    Boto::Plugins.send(:remove_const, :Auth)
    super
  end

  def test_returns_the_serialized_hash_without_the_fields_the_schema_omits
    _app, builder = boot_with_builder

    assert_equal({ id: 7, name: "Ana" }, builder.invoke(InProcessShop::Users::Show, env, id: 7))
  end

  def test_returns_the_serialized_list
    _app, builder = boot_with_builder

    assert_equal [{ sku: "a" }, { sku: "b" }], builder.invoke(InProcessShop::Items::Index, env)
  end

  def test_without_returns_the_value_is_given_as_it_is
    _app, builder = boot_with_builder

    assert_equal({ ok: true }, builder.invoke(InProcessShop::Ping::Show, env))
  end

  def test_nil_return_is_nil
    _app, builder = boot_with_builder

    assert_nil builder.invoke(InProcessShop::Quiet::Show, env)
  end

  def test_invalid_param_raises_unprocessable_with_the_errors
    _app, builder = boot_with_builder

    error = assert_raises(Boto::Error::Unprocessable) do
      builder.invoke(InProcessShop::Users::Show, env, id: "abc")
    end

    assert_equal [{ param: "id", message: "must be an Integer" }], error.errors
  end

  def test_string_is_coerced_to_the_declared_type
    _app, builder = boot_with_builder

    assert_equal({ id: 42, name: "Ana" }, builder.invoke(InProcessShop::Users::Show, env, id: "42"))
  end

  def test_body_kwarg_is_validated_by_the_schema
    _app, builder = boot_with_builder

    assert_equal({ name: "Bia" }, builder.invoke(InProcessShop::Orders::Create, env, body: { "name" => "Bia" }))
  end

  def test_body_kwarg_that_fails_the_schema_raises_unprocessable
    _app, builder = boot_with_builder

    assert_raises(Boto::Error::Unprocessable) do
      builder.invoke(InProcessShop::Orders::Create, env, body: "not a hash")
    end
  end

  def test_authorize_denial_raises_forbidden
    _app, builder = boot_with_builder

    error = assert_raises(Boto::Error::Forbidden) do
      builder.invoke(InProcessShop::Vault::Show, env_with_principal("someone-else"), id: 3)
    end

    assert_equal 403, error.status
  end

  def test_authorize_allowing_runs_the_endpoint
    _app, builder = boot_with_builder

    assert_equal({ id: 3 }, builder.invoke(InProcessShop::Vault::Show, env_with_principal("owner-3"), id: 3))
  end

  def test_rate_limit_over_the_limit_raises_too_many_requests
    _app, builder = boot_with_builder
    builder.invoke(InProcessShop::Throttled::Show, env, id: 9)

    error = assert_raises(Boto::Error::TooManyRequests) do
      builder.invoke(InProcessShop::Throttled::Show, env, id: 9)
    end

    assert_equal 429, error.status
  end

  def test_operation_failure_raises_the_error_of_its_http_status_with_the_code
    _app, builder = boot_with_builder

    error = assert_raises(Boto::App::InProcessCall::Failure) do
      builder.invoke(InProcessShop::Missing::Show, env)
    end

    assert_equal 404, error.status
    response = error.to_response
    assert_equal 404, response[0]
    assert_equal "not_found", JSON.parse(response[2][0])["code"]
    assert_equal "no such order", error.message
  end

  def test_unknown_endpoint_raises_argument_error_with_its_name
    _app, builder = boot_with_builder

    error = assert_raises(ArgumentError) { builder.invoke(InProcessNotRouted, env) }

    assert_includes error.message, "InProcessNotRouted"
  end

  def test_endpoint_with_events_cannot_be_invoked
    _app, builder = boot_with_builder

    error = assert_raises(ArgumentError) { builder.invoke(InProcessShop::Live::Stream, env) }

    assert_includes error.message, "InProcessShop::Live::Stream"
  end

  def test_redirect_comes_back_as_the_redirect_and_is_not_followed
    _app, builder = boot_with_builder

    redirect = builder.invoke(InProcessShop::Go::Show, env)

    assert_instance_of Boto::Endpoint::Redirect, redirect
    assert_equal "/after", redirect.location
    assert_equal 303, redirect.status
  end

  def test_redirect_with_returns_skips_the_schema_and_comes_back_as_it_is
    _app, builder = boot_with_builder

    redirect = builder.invoke(InProcessShop::Go::Page, env)

    assert_equal "/after", redirect.location
    assert_equal 302, redirect.status
  end

  def test_set_cookie_stays_queued_in_the_env_for_the_response
    _app, builder = boot_with_builder
    request_env = env

    assert_equal({ ok: true }, builder.invoke(InProcessShop::Jar::Hint, request_env))

    assert Boto::Endpoint::Cookies.queued?(request_env)
    assert_equal [[:set, "hint"]], request_env[Boto::Endpoint::Cookies::KEY].map { |action, name, _| [action, name] }
  end

  def test_check_invocable_refuses_a_different_authenticate
    error = assert_raises(Boto::App::BootError) do
      boot_checking(from: InProcessAuthShop::Auth::Secure, to: InProcessAuthShop::Auth::Open)
    end

    assert_includes error.message, "InProcessAuthShop::Auth::Secure"
    assert_includes error.message, "InProcessAuthShop::Auth::Open"
  end

  def test_check_invocable_refuses_a_target_that_runs_auth_when_the_caller_skips_it
    error = assert_raises(Boto::App::BootError) do
      boot_checking(from: InProcessAuthShop::Auth::Public, to: InProcessAuthShop::Auth::Open)
    end

    assert_includes error.message, "InProcessAuthShop::Auth::Public"
    assert_includes error.message, "InProcessAuthShop::Auth::Open"
  end

  def test_check_invocable_accepts_the_same_authenticate
    app = boot_checking(from: InProcessAuthShop::Auth::Secure, to: InProcessAuthShop::Auth::Secure)

    assert_instance_of Boto::App, app
  end

  def test_check_invocable_refuses_a_target_that_is_not_of_the_app
    error = assert_raises(Boto::App::BootError) do
      boot_checking(from: InProcessShop::Ping::Show, to: InProcessAuthShop::Auth::Open, namespace: InProcessShop)
    end

    assert_includes error.message, "InProcessAuthShop::Auth::Open"
  end

  def test_http_answer_is_the_same_as_before
    app, _builder = boot_with_builder
    response = Rack::MockRequest.new(app).get("/users/7")

    assert_equal 200, response.status
    assert_equal "application/json", response.headers["content-type"]
    assert_equal({ "id" => 7, "name" => "Ana" }, JSON.parse(response.body))
  end

  def test_the_targets_auth_refuses_a_request_without_credentials
    _app, builder = boot_strict

    error = assert_raises(Boto::App::InProcessCall::Rejected) { builder.invoke(InProcessAuthShop::Auth::Open, env) }

    assert_equal 401, error.status
    assert_equal "Bearer", error.to_response[1]["www-authenticate"]
  end

  def test_the_targets_auth_lets_an_authenticated_request_through
    _app, builder = boot_strict
    request = Rack::MockRequest.env_for("/", "HTTP_X_USER" => "ana")

    assert_equal({ ok: true }, builder.invoke(InProcessAuthShop::Auth::Open, request))
    assert_equal "ana", request["boto.principal"]
  end

  def test_a_target_that_skips_auth_runs_without_credentials
    _app, builder = boot_strict

    assert_equal({ ok: true }, builder.invoke(InProcessAuthShop::Auth::Public, env))
  end

  private

  def env = Rack::MockRequest.env_for("/")

  def boot_strict
    builder = nil
    plugins = [InProcessFakes::StrictAuth.new(env_name: "production"),
               InProcessFakes::RateLimit.new(env_name: "production")]
    app = Boto::App.new(namespace: InProcessAuthShop, plugins:, env_name: "production", error_output: StringIO.new,
                        extensions: [->(kept) { builder = kept }])
    [app, builder]
  end

  def env_with_principal(user)
    Rack::MockRequest.env_for("/").merge("boto.principal" => user)
  end

  def boot_with_builder(namespace: InProcessShop)
    builder = nil
    app = Boto::App.new(namespace: namespace, plugins: shop_plugins, env_name: "production",
                        error_output: StringIO.new, extensions: [->(kept) { builder = kept }])
    [app, builder]
  end

  def boot_checking(from:, to:, namespace: InProcessAuthShop)
    Boto::App.new(namespace: namespace, plugins: shop_plugins, env_name: "production", error_output: StringIO.new,
                  extensions: [->(builder) { builder.check_invocable!(from: from, to: to) }])
  end

  def shop_plugins
    [InProcessFakes::Auth.new(env_name: "production"), InProcessFakes::RateLimit.new(env_name: "production")]
  end
end
