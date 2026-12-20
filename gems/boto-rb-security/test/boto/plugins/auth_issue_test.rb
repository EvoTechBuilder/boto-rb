# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "jwt"

class Boto::Plugins::AuthIssueTest < Minitest::Test
  AUTH = Boto::Plugins::Auth
  SECRET = "s3cret-for-tests-padded-to-32-bytes"
  SUBJECT_APP = ->(env) { [200, {}, [env[AUTH::PRINCIPAL_KEY][:sub]]] }
  FORBIDDEN_APP = ->(_env) { raise "app must not run when auth fails" }

  def test_token_issued_by_issue_token_is_accepted_with_claims_as_principal
    token = build(strategy: :jwt, algorithms: ["HS256"], secret: SECRET).issue_token({ sub: "user-1" }, expires_in: 60)

    status, _headers, body = build(strategy: :jwt, algorithms: ["HS256"], secret: SECRET).call(
      bearer(token), SUBJECT_APP
    )

    assert_equal 200, status
    assert_equal ["user-1"], body
  end

  def test_jwt_subclass_issues_and_accepts_tokens
    strategy = Class.new(Boto::Authentication::Jwt) { def authenticate(claims) = { user: claims[:sub] } }
    plugin = build(strategy: strategy, algorithms: ["HS256"], secret: SECRET)
    token = plugin.issue_token({ sub: "user-2" }, expires_in: 60)

    status, _headers, _body = plugin.call(bearer(token), ->(_env) { [200, {}, []] })

    assert_equal 200, status
  end

  def test_expired_token_issued_in_the_past_is_refused_with_401
    past = Struct.new(:now).new(Time.now - 3600)
    token = Boto::Security::Token.issue({ sub: "user-1" }, expires_in: 60, algorithm: "HS256",
                                                           secret: SECRET, clock: past)

    status, _headers, _body = build(strategy: :jwt, algorithms: ["HS256"], secret: SECRET).call(
      bearer(token), FORBIDDEN_APP
    )

    assert_equal 401, status
  end

  def test_issue_token_with_bearer_strategy_raises_a_clear_error
    plugin = build(strategy: :bearer, tokens: ["t"])

    error = assert_raises(ArgumentError) { plugin.issue_token({ sub: "user-1" }, expires_in: 60) }

    assert_equal "issue_token needs a :jwt strategy, got Boto::Authentication::Bearer", error.message
  end

  def test_issue_token_with_public_key_raises_a_clear_error
    public_key = OpenSSL::PKey::RSA.generate(2048).public_key.to_pem
    plugin = build(strategy: :jwt, algorithms: ["RS256"], public_key: public_key)

    error = assert_raises(ArgumentError) { plugin.issue_token({ sub: "user-1" }, expires_in: 60) }

    assert_equal "this :jwt verifies with a public key and cannot issue tokens; " \
                 "pass private_key: to Boto::Security::Token.issue", error.message
  end

  def test_rs256_token_issued_with_private_key_is_accepted_by_public_key_strategy
    key = OpenSSL::PKey::RSA.generate(2048)
    token = Boto::Security::Token.issue({ sub: "user-3" }, expires_in: 60, algorithm: "RS256", private_key: key)

    status, _headers, body = build(strategy: :jwt, algorithms: ["RS256"], public_key: key.public_key.to_pem).call(
      bearer(token), SUBJECT_APP
    )

    assert_equal 200, status
    assert_equal ["user-3"], body
  end

  private

  def build(**)
    AUTH.new(env_name: "production", **)
  end

  def bearer(token)
    Rack::MockRequest.env_for("/", "HTTP_AUTHORIZATION" => "Bearer #{token}")
  end
end
