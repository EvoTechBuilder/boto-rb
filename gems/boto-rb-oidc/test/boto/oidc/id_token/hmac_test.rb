# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/jwks_fixtures"
require_relative "../../../support/provider_flow"

# HS256/HS384/HS512 id_tokens: the MAC key is the client_secret, never a key of the JWKS (OIDC Core 10.1).
class IdTokenHmacTest < Minitest::Test
  include JwksFixtures

  NONCE = "nonce-1"
  INTERVAL = 60
  ISSUER = Boto::Oidc::Testing::FakeProvider::ISSUER
  NOW = 1_000_000
  SECRET_32 = "a" * 32
  SECRET_48 = "b" * 48
  SECRET_64 = "c" * 64
  SHORT_SECRET = "short-secret-value"

  def setup
    @clock = Clock.new(NOW)
    @provider = ProviderFlow.new_provider(clock: @clock, key: RSA_KEY)
    @key_set = Boto::Oidc::KeySet.new(http: ProviderFlow::Http.new(@provider), jwks_uri: "#{ISSUER}/jwks",
                                      clock: @clock, refresh_interval: INTERVAL)
    @key_set.refresh!
  end

  def test_hs256_with_the_client_secret_is_accepted
    claims = verify(signed("HS256", SECRET_32), algorithms: %w[HS256])

    assert_equal "ana", claims["sub"]
  end

  def test_hs384_and_hs512_are_accepted_with_secrets_of_their_hash_size
    assert verify(signed("HS384", SECRET_48), algorithms: %w[HS384], client_secret: SECRET_48)
    assert verify(signed("HS512", SECRET_64), algorithms: %w[HS512], client_secret: SECRET_64)
  end

  def test_hs256_signed_with_another_secret_is_refused
    error = assert_raises(Boto::OAuth2::LoginError) { verify(signed("HS256", "z" * 32), algorithms: %w[HS256]) }

    assert_match(/signature/, error.message)
  end

  def test_hs_token_is_checked_with_the_client_secret_whatever_its_kid
    assert verify(signed("HS256", SECRET_32, kid: "ghost"), algorithms: %w[HS256])
    assert verify(signed("HS256", SECRET_32, kid: @provider.signing_kid), algorithms: %w[HS256])
  end

  def test_an_oct_key_of_the_jwks_is_never_the_hmac_secret
    oct = { "kty" => "oct", "kid" => "hmac-kid", "k" => JWT::Base64.url_encode(SECRET_32) }
    @key_set = key_set_over(JwksFixtures::FakeHttp.new(jwks_reply(oct)))
    token = signed("HS256", SECRET_32, kid: "hmac-kid")

    assert_nil @key_set.key("hmac-kid")
    error = assert_raises(Boto::OAuth2::LoginError) { verify(token, algorithms: %w[HS256], client_secret: "z" * 32) }
    assert_match(/signature/, error.message)
  end

  def test_hs_is_refused_when_only_rs256_is_accepted
    error = assert_raises(Boto::OAuth2::LoginError) { verify(signed("HS256", SECRET_32), algorithms: %w[RS256]) }

    assert_match(/algorithm is not accepted/, error.message)
  end

  def test_none_is_still_refused_with_a_client_secret
    error = assert_raises(ArgumentError) { build(algorithms: %w[RS256 none]) }

    assert_match(/refused/, error.message)
  end

  def test_hs_without_client_secret_is_refused_at_construction
    %w[HS256 HS384 HS512].each do |algorithm|
      error = assert_raises(ArgumentError) { build(algorithms: [algorithm], client_secret: nil) }

      assert_equal "id_token algorithm #{algorithm} needs client_secret", error.message
    end
  end

  def test_short_client_secret_is_refused_at_construction_without_showing_it
    error = assert_raises(ArgumentError) { build(algorithms: %w[HS256], client_secret: SHORT_SECRET) }

    assert_equal "id_token algorithm HS256 needs a client_secret of at least 32 bytes", error.message
    refute_includes error.message, SHORT_SECRET
    error = assert_raises(ArgumentError) { build(algorithms: %w[HS512], client_secret: SECRET_48) }
    assert_equal "id_token algorithm HS512 needs a client_secret of at least 64 bytes", error.message
  end

  def test_the_secret_size_is_counted_in_bytes
    assert build(algorithms: %w[HS256], client_secret: "é" * 16)
  end

  def test_client_secret_must_be_a_string
    error = assert_raises(ArgumentError) { build(client_secret: 12_345) }

    assert_equal "client_secret must be a String", error.message
  end

  def test_inspect_never_shows_the_client_secret
    refute_includes build.inspect, SECRET_32
  end

  private

  def build(algorithms: %w[HS256], client_secret: SECRET_32, **)
    Boto::Oidc::IdToken.new(key_set: @key_set, issuer_check: Boto::Oidc::IssuerCheck.new(issuer: ISSUER),
                            audience: ProviderFlow::CLIENT_ID, clock: @clock, algorithms: algorithms,
                            client_secret: client_secret, **)
  end

  def verify(token, **)
    build(**).verify(token, nonce: NONCE)
  end

  def key_set_over(http)
    Boto::Oidc::KeySet.new(http: http, jwks_uri: "#{ISSUER}/jwks", clock: @clock, refresh_interval: INTERVAL)
                      .tap(&:refresh!)
  end

  # A token signed with the given key: the client_secret for HS*, the provider's own kid by default.
  def signed(alg, key, kid: @provider.signing_kid)
    payload = { "iss" => ISSUER, "aud" => ProviderFlow::CLIENT_ID, "sub" => "ana", "nonce" => NONCE,
                "iat" => NOW, "exp" => NOW + 300, "auth_time" => NOW }
    JWT.encode(payload, key, alg, "kid" => kid)
  end
end
