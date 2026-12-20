# frozen_string_literal: true

require "test_helper"
require "jwt"
require "rack/mock"

class Boto::Authentication::JwtTest < Minitest::Test
  SECRET = "s3cret-for-tests-padded-to-32-bytes"
  ISSUER = "boto-issuer"
  AUDIENCE = "boto-api"

  def self.rsa_key
    @rsa_key ||= OpenSSL::PKey::RSA.generate(2048)
  end

  def strategy(**)
    Boto::Authentication::Jwt.new(algorithms: ["HS256"], secret: SECRET, **)
  end

  def env_with(authorization)
    Rack::MockRequest.env_for("/", "HTTP_AUTHORIZATION" => authorization)
  end

  def bearer(token)
    env_with("Bearer #{token}")
  end

  def hs256(claims, secret: SECRET)
    JWT.encode(claims, secret, "HS256")
  end

  def valid_claims(**extra)
    { "sub" => "user-1", "exp" => Time.now.to_i + 60 }.merge(extra.transform_keys(&:to_s))
  end

  def test_valid_hs256_token_returns_frozen_symbol_claims
    principal = strategy.call(bearer(hs256(valid_claims(role: "admin"))))

    assert_equal "user-1", principal[:sub]
    assert_equal "admin", principal[:role]
    assert_predicate principal, :frozen?
    assert principal.keys.all? { it.is_a?(Symbol) }
  end

  def test_wrong_signature_is_rejected
    token = hs256(valid_claims, secret: "other-secret")

    assert_nil strategy.call(bearer(token))
  end

  def test_expired_token_is_rejected
    token = hs256(valid_claims("exp" => Time.now.to_i - 10))

    assert_nil strategy.call(bearer(token))
  end

  def test_token_without_exp_is_rejected
    token = hs256({ "sub" => "user-1" })

    assert_nil strategy.call(bearer(token))
  end

  def test_alg_outside_allowlist_is_rejected_for_rs256_token
    key = self.class.rsa_key
    token = JWT.encode(valid_claims, key, "RS256")
    verifier = strategy(algorithms: ["HS256"], secret: SECRET)

    assert_nil verifier.call(bearer(token))
  end

  def test_alg_outside_allowlist_is_rejected_for_hs256_token
    key = self.class.rsa_key
    verifier = strategy(algorithms: ["RS256"], secret: nil, public_key: key.public_key.to_pem)
    token = hs256(valid_claims)

    assert_nil verifier.call(bearer(token))
  end

  def test_none_algorithm_token_is_rejected
    token = JWT.encode(valid_claims, nil, "none")

    assert_nil strategy.call(bearer(token))
  end

  def test_wrong_issuer_is_rejected_when_configured
    verifier = strategy(issuer: ISSUER)

    assert_nil verifier.call(bearer(hs256(valid_claims(iss: "other"))))
    refute_nil verifier.call(bearer(hs256(valid_claims(iss: ISSUER))))
  end

  def test_wrong_audience_is_rejected_when_configured
    verifier = strategy(audience: AUDIENCE)

    assert_nil verifier.call(bearer(hs256(valid_claims(aud: "other"))))
    refute_nil verifier.call(bearer(hs256(valid_claims(aud: AUDIENCE))))
  end

  def test_issuer_and_audience_are_not_checked_when_unset
    assert strategy.call(bearer(hs256(valid_claims(iss: "anything", aud: "anything"))))
  end

  def test_leeway_accepts_recently_expired_token
    token = hs256(valid_claims("exp" => Time.now.to_i - 5))

    assert_nil strategy(leeway: 0).call(bearer(token))
    refute_nil strategy(leeway: 10).call(bearer(token))
  end

  def test_missing_header_is_rejected
    assert_nil strategy.call(Rack::MockRequest.env_for("/"))
  end

  def test_basic_scheme_is_rejected
    assert_nil strategy.call(env_with("Basic dXNlcjpwYXNz"))
  end

  def test_none_in_algorithms_raises
    error = assert_raises(ArgumentError) { strategy(algorithms: ["none"]) }
    assert_match(/none/, error.message)
  end

  def test_none_in_any_case_raises
    assert_raises(ArgumentError) { strategy(algorithms: ["NoNe"]) }
  end

  def test_empty_algorithms_raises
    assert_raises(ArgumentError) { strategy(algorithms: []) }
  end

  def test_without_key_raises
    assert_raises(ArgumentError) { strategy(secret: nil) }
  end

  def test_with_secret_and_public_key_raises
    assert_raises(ArgumentError) { strategy(public_key: self.class.rsa_key.public_key.to_pem) }
  end

  def test_negative_leeway_raises
    assert_raises(ArgumentError) { strategy(leeway: -1) }
  end

  def test_secret_lambda_is_resolved
    verifier = strategy(secret: -> { SECRET })

    refute_nil verifier.call(bearer(hs256(valid_claims)))
  end

  def test_rs256_with_public_key_pem_string
    key = self.class.rsa_key
    verifier = strategy(algorithms: ["RS256"], secret: nil, public_key: key.public_key.to_pem)
    token = JWT.encode(valid_claims, key, "RS256")

    principal = verifier.call(bearer(token))
    assert_equal "user-1", principal[:sub]
  end

  def test_algorithms_array_of_the_caller_is_not_frozen
    algorithms = ["HS256"]

    strategy(algorithms: algorithms)

    refute_predicate algorithms, :frozen?
  end

  def test_mutating_algorithms_after_build_does_not_change_verification
    algorithms = [+"HS256"]
    verifier = strategy(algorithms: algorithms)

    algorithms[0].replace("RS256")
    algorithms << "ES256"

    refute_nil verifier.call(bearer(hs256(valid_claims)))
  end

  def test_mutating_secret_after_build_does_not_change_verification
    secret = +SECRET
    verifier = strategy(secret: secret)

    secret.replace("changed")

    refute_nil verifier.call(bearer(hs256(valid_claims)))
  end

  def test_lambda_secret_is_not_read_on_new
    reads = []
    Boto::Authentication::Jwt.new(algorithms: ["HS256"], secret: lambda {
      reads << :read
      SECRET
    })

    assert_empty reads
  end

  def test_load_reads_lambda_secret_once
    reads = []
    verifier = strategy(secret: lambda {
      reads << :read
      SECRET
    })

    assert_same verifier, verifier.load!
    verifier.load!

    assert_equal 1, reads.size
  end

  def test_first_call_loads_lambda_secret_when_not_loaded
    reads = []
    verifier = strategy(secret: lambda {
      reads << :read
      SECRET
    })

    refute_nil verifier.call(bearer(hs256(valid_claims)))
    assert_equal 1, reads.size
  end

  def test_issue_loads_lambda_secret_when_not_loaded
    reads = []
    verifier = strategy(secret: lambda {
      reads << :read
      SECRET
    })

    verifier.issue({ "sub" => "user-1" }, expires_in: 60)

    assert_equal 1, reads.size
  end

  def test_lambda_returning_empty_secret_raises_on_load
    verifier = strategy(secret: -> { "" })

    assert_raises(ArgumentError) { verifier.load! }
  end

  def test_secret_from_lambda_is_copied_and_frozen
    secret = +SECRET
    verifier = strategy(secret: -> { secret })
    verifier.load!

    secret.replace("changed")

    refute_nil verifier.call(bearer(hs256(valid_claims)))
    assert_predicate verifier.instance_variable_get(:@key), :frozen?
  end

  def test_mutating_issuer_after_build_does_not_change_verification
    issuer = +ISSUER
    verifier = strategy(issuer: issuer)

    issuer.replace("other")

    refute_nil verifier.call(bearer(hs256(valid_claims(iss: ISSUER))))
    assert_nil verifier.call(bearer(hs256(valid_claims(iss: "other"))))
  end

  def test_challenge_uses_realm
    assert_equal 'Bearer realm="Boto"', strategy.challenge
    assert_equal 'Bearer realm="Api"', strategy(realm: "Api").challenge
  end

  def test_security_scheme
    assert_equal(
      { "type" => "http", "scheme" => "bearer", "bearerFormat" => "JWT" },
      strategy.security_scheme
    )
  end

  # Records the claims it gets, so a test can tell whether #authenticate ran at all.
  class RecordingJwt < Boto::Authentication::Jwt
    attr_reader :received

    def authenticate(claims)
      @received = claims
      { user: claims["sub"] }.freeze
    end
  end

  def recording
    RecordingJwt.new(algorithms: ["HS256"], secret: SECRET)
  end

  def test_subclass_gets_verified_claims_with_string_keys
    verifier = recording

    assert_equal({ user: "user-1" }, verifier.call(bearer(hs256(valid_claims))))
    assert_equal "user-1", verifier.received["sub"]
  end

  def test_subclass_is_not_called_for_wrong_signature
    verifier = recording

    assert_nil verifier.call(bearer(hs256(valid_claims, secret: "other-secret")))
    assert_nil verifier.received
  end

  def test_subclass_is_not_called_for_expired_token
    verifier = recording

    assert_nil verifier.call(bearer(hs256(valid_claims("exp" => Time.now.to_i - 10))))
    assert_nil verifier.received
  end

  def test_subclass_is_not_called_without_token
    verifier = recording

    assert_nil verifier.call(Rack::MockRequest.env_for("/"))
    assert_nil verifier.received
  end

  def test_subclass_returning_nil_rejects_the_token
    rejecting = Class.new(Boto::Authentication::Jwt) { def authenticate(_claims) = nil }
    verifier = rejecting.new(algorithms: ["HS256"], secret: SECRET)

    assert_nil verifier.call(bearer(hs256(valid_claims)))
  end

  def test_hs256_accepts_a_32_byte_secret_and_refuses_thirty_one
    assert_raises(ArgumentError) { strategy(secret: "a" * 31).load! }
    assert_instance_of Boto::Authentication::Jwt, strategy(secret: "a" * 32).tap(&:load!)
  end

  def test_hs512_requires_a_64_byte_secret
    assert_raises(ArgumentError) { strategy(algorithms: ["HS512"], secret: "a" * 63).load! }
    assert_instance_of Boto::Authentication::Jwt, strategy(algorithms: ["HS512"], secret: "a" * 64).tap(&:load!)
  end

  def test_several_hmac_algorithms_use_the_strongest_minimum
    assert_raises(ArgumentError) { strategy(algorithms: %w[HS256 HS512], secret: "a" * 32).load! }
    assert_instance_of Boto::Authentication::Jwt,
                       strategy(algorithms: %w[HS256 HS512], secret: "a" * 64).tap(&:load!)
  end

  def test_short_secret_error_names_the_size_but_not_the_value
    error = assert_raises(ArgumentError) { strategy(secret: "segredo-curto").load! }

    assert_includes error.message, "32 bytes"
    refute_includes error.message, "segredo-curto"
  end

  def test_lambda_secret_is_checked_when_loaded
    verifier = strategy(secret: -> { "curto" })

    assert_raises(ArgumentError) { verifier.load! }
  end
end
