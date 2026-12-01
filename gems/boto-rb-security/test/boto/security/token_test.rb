# frozen_string_literal: true

require "test_helper"
require "jwt"

class Boto::Security::TokenTest < Minitest::Test
  TOKEN = Boto::Security::Token
  SECRET = "s3cret-for-tests"
  NOW = Time.now.to_i
  FIXED_CLOCK = Struct.new(:now).new(Time.at(NOW))

  def test_random_has_32_bytes_of_urlsafe_base64_by_default
    token = TOKEN.random

    assert_equal 43, token.length
    assert_match(/\A[A-Za-z0-9_-]+\z/, token)
  end

  def test_random_values_differ
    refute_equal TOKEN.random, TOKEN.random
  end

  def test_random_rejects_non_positive_sizes
    assert_raises(ArgumentError) { TOKEN.random(0) }
    assert_raises(ArgumentError) { TOKEN.random("32") }
  end

  def test_issue_requires_expires_in
    assert_raises(ArgumentError) { TOKEN.issue({ sub: 1 }, algorithm: "HS256", secret: SECRET) }
  end

  def test_issue_rejects_non_positive_expires_in
    assert_raises(ArgumentError) { issue(expires_in: 0) }
    assert_raises(ArgumentError) { issue(expires_in: "60") }
  end

  def test_issue_rejects_non_hash_claims
    assert_raises(ArgumentError) { issue("sub") }
  end

  def test_issue_refuses_none_algorithm_in_any_case
    assert_raises(ArgumentError) { issue(algorithm: "none") }
    assert_raises(ArgumentError) { issue(algorithm: "NONE") }
  end

  def test_issue_requires_exactly_one_key
    assert_raises(ArgumentError) { issue(secret: SECRET, private_key: "pem") }
    assert_raises(ArgumentError) { issue(secret: nil, private_key: nil) }
  end

  def test_payload_carries_claims_and_registered_times
    payload = decode(issue({ sub: 1 }, issuer: "boto-issuer", audience: "boto-api"))

    assert_equal 1, payload["sub"]
    assert_equal NOW, payload["iat"]
    assert_equal NOW + 60, payload["exp"]
    assert_equal "boto-issuer", payload["iss"]
    assert_equal "boto-api", payload["aud"]
  end

  def test_iss_and_aud_are_omitted_when_not_given
    payload = decode(issue({ sub: 1 }))

    refute payload.key?("iss")
    refute payload.key?("aud")
  end

  def test_caller_cannot_override_registered_times
    payload = decode(issue({ sub: 1, exp: 1, iat: 1 }))

    assert_equal NOW + 60, payload["exp"]
    assert_equal NOW, payload["iat"]
  end

  def test_private_key_as_pem_string_or_object_signs_rs256
    key = OpenSSL::PKey::RSA.generate(2048)
    options = { expires_in: 60, algorithm: "RS256", clock: FIXED_CLOCK }

    from_pem = TOKEN.issue({ sub: 1 }, private_key: key.to_pem, **options)
    from_object = TOKEN.issue({ sub: 1 }, private_key: key, **options)

    assert_equal 1, JWT.decode(from_pem, key.public_key, true, algorithm: "RS256").first["sub"]
    assert_equal 1, JWT.decode(from_object, key.public_key, true, algorithm: "RS256").first["sub"]
  end

  private

  # Secret is the default key, unless the test passes one of secret:/private_key: itself.
  def issue(claims = { sub: 1 }, expires_in: 60, algorithm: "HS256", **options)
    options = { secret: SECRET }.merge(options) unless options.key?(:secret) || options.key?(:private_key)
    TOKEN.issue(claims, expires_in: expires_in, algorithm: algorithm, clock: FIXED_CLOCK, **options)
  end

  def decode(token)
    JWT.decode(token, SECRET, true, algorithm: "HS256").first
  end
end
