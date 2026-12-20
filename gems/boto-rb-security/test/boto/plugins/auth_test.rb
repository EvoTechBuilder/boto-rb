# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "json"
require "jwt"

class Boto::Plugins::AuthTest < Minitest::Test
  AUTH = Boto::Plugins::Auth
  JWT_SECRET = "s3cret-for-tests-padded-to-32-bytes"
  PRINCIPAL_APP = ->(env) { [200, {}, [env[AUTH::PRINCIPAL_KEY].inspect]] }
  FORBIDDEN_APP = ->(_env) { raise "app must not run when auth fails" }

  def teardown
    Boto::Authentication.send(:remove_const, :Foo) if Boto::Authentication.const_defined?(:Foo, false)
  end

  def test_scope_and_plugin_name
    assert_equal :endpoint, AUTH.scope
    assert_equal :auth, AUTH.plugin_name
  end

  def test_unknown_strategy_raises
    error = assert_raises(ArgumentError) { build(strategy: :nope) }

    assert_equal "unknown auth strategy :nope", error.message
  end

  def test_invalid_strategy_name_raises
    assert_raises(ArgumentError) { build(strategy: "Basic") }
    assert_raises(ArgumentError) { build(strategy: :"api-key") }
  end

  def test_resolves_strategy_class_from_name
    basic = build(strategy: :basic, credentials: { "admin" => "s3cret" })

    assert_instance_of Boto::Authentication::Basic, basic.strategy
    assert_instance_of Boto::Authentication::Bearer, build(strategy: :bearer, tokens: ["t"]).strategy
    assert_instance_of Boto::Authentication::ApiKey, build(strategy: :api_key, keys: { "ci" => "k" }).strategy
  end

  def test_resolves_strategy_class_that_inherits_authentication
    plugin = build(strategy: Boto::Authentication::Bearer, tokens: ["t"])

    assert_instance_of Boto::Authentication::Bearer, plugin.strategy
  end

  def test_symbol_resolves_a_new_authentication_subclass
    Boto::Authentication.const_set(:Foo, Class.new(Boto::Authentication) { def authenticate(_env) = { foo: true } })

    assert_instance_of Boto::Authentication::Foo, build(strategy: :foo).strategy
  end

  def test_class_that_does_not_inherit_authentication_raises
    error = assert_raises(ArgumentError) { build(strategy: String) }

    assert_equal "unknown auth strategy String", error.message
  end

  def test_jwt_and_signature_resolve_by_name
    assert_instance_of Boto::Authentication::Jwt,
                       build(strategy: :jwt, algorithms: ["HS256"], secret: JWT_SECRET).strategy
    assert_instance_of Boto::Authentication::Signature, build(strategy: :signature, secret: "s3cret").strategy
  end

  def test_success_stores_principal_and_calls_app
    status, _headers, body = build(strategy: :basic, credentials: { "admin" => "s3cret" }).call(
      env_with("Basic YWRtaW46czNjcmV0"), PRINCIPAL_APP
    )

    assert_equal 200, status
    assert_equal({ user: "admin" }.inspect, body.first)
  end

  def test_failure_returns_401_without_details
    status, headers, body = build(strategy: :basic, credentials: { "admin" => "s3cret" }).call(
      env_with("Basic YWRtaW46d3Jvbmc="), FORBIDDEN_APP
    )

    assert_equal 401, status
    assert_equal 'Basic realm="Boto"', headers["www-authenticate"]
    assert_equal "application/problem+json", headers["content-type"]
    assert_equal({ "type" => "about:blank", "title" => "Unauthorized", "status" => 401 }, JSON.parse(body.join))
  end

  def test_a_scheme_answers_its_own_response_when_there_is_no_principal
    redirecting = Class.new(Boto::Authentication) do
      def authenticate(_env) = nil
      def unauthorized(_env) = [302, { "location" => "/login" }, []]
    end
    status, headers, = build(strategy: redirecting).call(env_with(nil), FORBIDDEN_APP)

    assert_equal 302, status
    assert_equal "/login", headers["location"]
  end

  def test_attach_reaches_the_default_scheme_and_the_named_ones
    recording = Class.new(Boto::Authentication) do
      attr_reader :attached_to

      def authenticate(_env) = nil
      def attach(app) = @attached_to = app
    end
    plugin = build(strategy: recording, strategies: { admin: { strategy: recording } })
    plugin.attach(:app)

    assert_equal :app, plugin.strategy.attached_to
    assert_equal :app, plugin.for_strategy(:admin).strategy.attached_to
  end

  def test_jwt_subclass_return_value_becomes_the_principal
    strategy = Class.new(Boto::Authentication::Jwt) { def authenticate(claims) = { user: claims["sub"] } }
    status, _headers, body = build(strategy: strategy, algorithms: ["HS256"], secret: JWT_SECRET).call(
      jwt_env(valid_claims), PRINCIPAL_APP
    )

    assert_equal 200, status
    assert_equal({ user: "user-1" }.inspect, body.first)
  end

  def test_jwt_subclass_returning_nil_answers_401
    strategy = Class.new(Boto::Authentication::Jwt) { def authenticate(_claims) = nil }
    status, _headers, _body = build(strategy: strategy, algorithms: ["HS256"], secret: JWT_SECRET).call(
      jwt_env(valid_claims), FORBIDDEN_APP
    )

    assert_equal 401, status
  end

  def test_expired_jwt_answers_401_without_calling_the_subclass
    calls = []
    strategy = Class.new(Boto::Authentication::Jwt) { define_method(:authenticate) { |claims| calls << claims } }
    status, _headers, _body = build(strategy: strategy, algorithms: ["HS256"], secret: JWT_SECRET).call(
      jwt_env(valid_claims("exp" => Time.now.to_i - 10)), FORBIDDEN_APP
    )

    assert_equal 401, status
    assert_empty calls
  end

  def test_start_loads_the_strategy_secrets
    reads = []
    plugin = build(strategy: :bearer, tokens: lambda {
      reads << :read
      ["t"]
    })

    assert_empty reads
    plugin.start
    assert_equal 1, reads.size
  end

  def test_start_propagates_a_secret_that_cannot_be_read
    plugin = build(strategy: :basic, credentials: -> { raise KeyError, "key not found: :admin" })

    assert_raises(KeyError) { plugin.start }
  end

  def test_exposes_strategy_object
    plugin = build(strategy: :bearer, tokens: ["t"])

    assert_instance_of Boto::Authentication::Bearer, plugin.strategy
    assert_equal 'Bearer realm="Boto"', plugin.strategy.challenge
  end

  def test_error_statuses_are_401_for_a_strategy_without_error_statuses
    assert_equal [401], build(strategy: :bearer, tokens: ["t"]).error_statuses
  end

  def test_error_statuses_add_the_statuses_of_the_strategy
    plugin = build(strategy: :bearer, tokens: ["t"])
    strategy = Object.new
    strategy.define_singleton_method(:error_statuses) { [413] }
    plugin.define_singleton_method(:strategy) { strategy }

    assert_equal [401, 413], plugin.error_statuses
  end

  def test_old_scheme_aliases_are_gone
    assert_raises(NameError) { AUTH::Bearer }
    assert_raises(NameError) { AUTH::Jwt }
  end

  def test_unknown_constant_still_raises_name_error
    assert_raises(NameError) { AUTH::Nope }
  end

  private

  def build(**)
    AUTH.new(env_name: "production", **)
  end

  def env_with(header)
    Rack::MockRequest.env_for("/", "HTTP_AUTHORIZATION" => header)
  end

  def valid_claims(**extra)
    { "sub" => "user-1", "exp" => Time.now.to_i + 60 }.merge(extra.transform_keys(&:to_s))
  end

  def jwt_env(claims, secret: JWT_SECRET)
    env_with("Bearer #{JWT.encode(claims, secret, 'HS256')}")
  end
end
