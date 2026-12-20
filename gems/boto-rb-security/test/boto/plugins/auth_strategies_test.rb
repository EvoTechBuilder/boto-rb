# frozen_string_literal: true

require "test_helper"
require "rack/mock"

class Boto::Plugins::AuthStrategiesTest < Minitest::Test
  AUTH = Boto::Plugins::Auth
  SECRET = "s3cret-for-tests-padded-to-32-bytes"
  OTHER_SECRET = "other-secret-padded-to-32-bytes-ok"
  OK_APP = ->(_env) { [200, {}, []] }
  FORBIDDEN_APP = ->(_env) { raise "app must not run when auth fails" }

  def test_named_strategy_is_built_from_strategies
    plugin = build(strategies: { admin: jwt_definition(SECRET) })

    assert plugin.named_strategy?(:admin)
    assert_instance_of Boto::Authentication::Jwt, plugin.for_strategy(:admin).strategy
  end

  def test_named_strategy_accepts_symbol_and_string_and_refuses_unknown_names
    plugin = build(strategies: { admin: jwt_definition(SECRET) })

    assert plugin.named_strategy?("admin")
    refute plugin.named_strategy?(:partner)
    refute plugin.named_strategy?(nil)
  end

  def test_for_strategy_shares_the_same_instance
    plugin = build(strategies: { admin: jwt_definition(SECRET) })

    assert_same plugin.for_strategy(:admin).strategy, plugin.for_strategy(:admin).strategy
  end

  def test_for_strategy_sets_scheme_name_and_keeps_main_strategy
    plugin = build(strategies: { admin: jwt_definition(SECRET) })
    copy = plugin.for_strategy(:admin)

    assert_equal "admin", copy.scheme_name
    assert_nil plugin.scheme_name
    assert_instance_of Boto::Authentication::Bearer, plugin.strategy
  end

  def test_for_strategy_with_unknown_name_raises
    plugin = build(strategies: { admin: jwt_definition(SECRET) })

    error = assert_raises(ArgumentError) { plugin.for_strategy(:partner) }

    assert_equal "unknown auth strategy :partner", error.message
  end

  def test_strategies_must_be_a_hash
    error = assert_raises(ArgumentError) { build(strategies: [:admin]) }

    assert_equal "auth strategies must be a Hash, got Array", error.message
  end

  def test_strategy_name_must_be_a_symbol_in_the_strategy_format
    assert_raises(ArgumentError) { build(strategies: { "admin" => jwt_definition(SECRET) }) }
    assert_raises(ArgumentError) { build(strategies: { Admin: jwt_definition(SECRET) }) }
    assert_raises(ArgumentError) { build(strategies: { "admin-x": jwt_definition(SECRET) }) }
  end

  def test_strategy_definition_needs_a_strategy_key
    error = assert_raises(ArgumentError) { build(strategies: { admin: { algorithms: %w[HS256] } }) }

    assert_equal "auth strategy :admin must be a Hash with a strategy: key", error.message
  end

  def test_strategy_name_cannot_be_a_built_in_scheme
    error = assert_raises(ArgumentError) { build(strategies: { jwt: jwt_definition(SECRET) }) }

    assert_equal "auth strategy name :jwt is a built-in scheme; pick another name", error.message
  end

  def test_start_loads_named_strategy_secrets_once
    reads = []
    secret = lambda {
      reads << :read
      SECRET
    }
    plugin = build(strategies: { admin: jwt_definition(secret) })

    assert_empty reads
    plugin.start
    plugin.start

    assert_equal 1, reads.size
  end

  def test_start_propagates_a_named_strategy_secret_that_cannot_be_read
    plugin = build(strategies: { admin: jwt_definition(-> { raise KeyError, "key not found: ADMIN_JWT_SECRET" }) })

    assert_raises(KeyError) { plugin.start }
  end

  def test_issue_token_with_strategy_is_accepted_by_the_named_strategy
    plugin = build(strategies: { admin: jwt_definition(SECRET) })
    token = plugin.issue_token({ sub: "admin-1" }, expires_in: 60, strategy: :admin)

    status, _headers, _body = plugin.for_strategy(:admin).call(bearer(token), OK_APP)

    assert_equal 200, status
  end

  def test_token_signed_by_another_secret_is_refused_by_the_named_strategy
    plugin = build(strategies: { admin: jwt_definition(SECRET) })
    token = Boto::Security::Token.issue({ sub: "admin-1" }, expires_in: 60, algorithm: "HS256", secret: OTHER_SECRET)

    status, _headers, _body = plugin.for_strategy(:admin).call(bearer(token), FORBIDDEN_APP)

    assert_equal 401, status
  end

  def test_issue_token_with_unknown_strategy_raises
    plugin = build(strategies: { admin: jwt_definition(SECRET) })

    error = assert_raises(ArgumentError) do
      plugin.issue_token({ sub: "admin-1" }, expires_in: 60, strategy: :partner)
    end

    assert_equal "unknown auth strategy :partner", error.message
  end

  def test_issue_token_with_non_jwt_named_strategy_raises
    plugin = build(strategies: { partner: { strategy: :bearer, tokens: ["t"] } })

    error = assert_raises(ArgumentError) do
      plugin.issue_token({ sub: "partner-1" }, expires_in: 60, strategy: :partner)
    end

    assert_equal "issue_token needs a :jwt strategy, got Boto::Authentication::Bearer", error.message
  end

  private

  def build(strategies: {})
    AUTH.new(env_name: "production", strategy: :bearer, tokens: ["t"], strategies: strategies)
  end

  def jwt_definition(secret)
    { strategy: :jwt, algorithms: ["HS256"], secret: secret }
  end

  def bearer(token)
    Rack::MockRequest.env_for("/", "HTTP_AUTHORIZATION" => "Bearer #{token}")
  end
end
