# frozen_string_literal: true

require "test_helper"
require "jwt"
require_relative "../../../support/jwks_fixtures"
require_relative "../../../support/provider_flow"

class RefreshCheckTest < Minitest::Test
  include JwksFixtures

  NONCE = "nonce-1"
  INTERVAL = 60
  ISSUER = Boto::Oidc::Testing::FakeProvider::ISSUER
  NOW = 1_000_000
  OTHER_KEY = OpenSSL::PKey::RSA.new(2048)
  LOGIN_CLAIMS = { "iss" => ISSUER, "aud" => ProviderFlow::CLIENT_ID, "sub" => "ana", "nonce" => NONCE,
                   "iat" => NOW, "exp" => NOW + 300, "auth_time" => NOW }.freeze
  REFRESH_CLAIMS = LOGIN_CLAIMS.merge("nonce" => nil, "iat" => NOW + 1, "exp" => NOW + 301).freeze
  RefreshCheck = Boto::Oidc::IdToken::RefreshCheck

  def setup
    @clock = Clock.new(NOW)
    @provider = ProviderFlow.new_provider(clock: @clock, key: RSA_KEY)
    key_set = Boto::Oidc::KeySet.new(http: ProviderFlow::Http.new(@provider), jwks_uri: "#{ISSUER}/jwks",
                                     clock: @clock, refresh_interval: INTERVAL)
    key_set.refresh!
    @key_set = key_set
    @original = original_token
  end

  def test_a_valid_refresh_passes_and_returns_its_claims
    assert_equal "ana", check(refreshed)["sub"]
  end

  def test_a_different_subject_is_refused
    assert_refused(refreshed(sub: "bia"), /sub/)
  end

  def test_a_different_issuer_is_refused_by_the_id_token_checks
    assert_refused(refreshed(iss: "https://evil.test"), /issuer/)
  end

  def test_a_different_auth_time_is_refused
    assert_refused(refreshed(auth_time: NOW + 1), /auth_time/)
  end

  def test_auth_time_is_not_compared_when_the_login_had_none
    assert check(refreshed(auth_time: NOW + 1), original: original_token(auth_time: nil))
  end

  def test_the_max_age_of_the_provider_does_not_apply_to_a_refresh
    @clock.now = NOW + 120

    assert check(refreshed(iat: NOW + 120, exp: NOW + 420), max_age: 60)
  end

  def test_a_signature_by_another_key_is_refused
    assert_refused(refreshed(key: OTHER_KEY), /signature/)
  end

  def test_a_different_audience_is_refused
    original = original_token(aud: [ProviderFlow::CLIENT_ID, "other-app"], azp: ProviderFlow::CLIENT_ID)
    token = refreshed(aud: [ProviderFlow::CLIENT_ID, "third-app"], azp: ProviderFlow::CLIENT_ID)

    assert_refused(token, /aud/, original:, trusted_audiences: %w[other-app third-app])
  end

  def test_the_same_audiences_in_another_order_pass
    original = original_token(aud: [ProviderFlow::CLIENT_ID, "other-app"], azp: ProviderFlow::CLIENT_ID)
    token = refreshed(aud: ["other-app", ProviderFlow::CLIENT_ID], azp: ProviderFlow::CLIENT_ID)

    assert check(token, original:, trusted_audiences: ["other-app"])
  end

  def test_a_different_azp_is_refused
    assert_refused(refreshed(azp: ProviderFlow::CLIENT_ID), /azp/, original: original_token(azp: nil))
  end

  def test_a_different_nonce_is_refused_when_the_refresh_has_one
    assert_refused(refreshed(nonce: "nonce-2"), /nonce/)
  end

  def test_a_refresh_with_the_same_nonce_passes
    assert check(refreshed(nonce: NONCE))
  end

  def test_a_nonce_is_refused_when_the_login_had_none
    assert_refused(refreshed(nonce: NONCE), /nonce/, original: original_token(nonce: nil))
  end

  def test_an_expired_login_token_does_not_block_the_check
    assert check(refreshed, original: original_token(exp: NOW - 1000))
  end

  def test_an_expired_refresh_token_is_refused
    assert_refused(refreshed(exp: NOW - 31), /expired/)
  end

  def test_without_a_login_token_only_the_new_one_is_checked
    assert check(refreshed(sub: "bia"), original: nil)
    assert_refused(refreshed(exp: NOW - 31), /expired/, original: nil)
  end

  private

  def check(token, original: @original, **)
    RefreshCheck.new(verifier(**)).verify(token, original)
  end

  def verifier(**)
    Boto::Oidc::IdToken.new(key_set: @key_set, issuer_check: Boto::Oidc::IssuerCheck.new(issuer: ISSUER),
                            audience: ProviderFlow::CLIENT_ID, clock: @clock, **)
  end

  def assert_refused(token, pattern, **)
    error = assert_raises(Boto::OAuth2::LoginError) { check(token, **) }
    assert_match(pattern, error.message)
  end

  def original_token(**changes) = signed(LOGIN_CLAIMS.merge(stringify(changes)))

  def refreshed(key: RSA_KEY, **changes) = signed(REFRESH_CLAIMS.merge(stringify(changes)), key:)

  def signed(claims, key: RSA_KEY)
    JWT.encode(claims.compact, key, "RS256", "kid" => @provider.signing_kid)
  end

  def stringify(changes) = changes.transform_keys(&:to_s)
end
