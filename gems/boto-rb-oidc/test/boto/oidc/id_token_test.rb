# frozen_string_literal: true

require "test_helper"
require_relative "../../support/jwks_fixtures"
require_relative "../../support/provider_flow"

class IdTokenTest < Minitest::Test
  include JwksFixtures

  NONCE = "nonce-1"
  INTERVAL = 60
  ISSUER = Boto::Oidc::Testing::FakeProvider::ISSUER
  NOW = 1_000_000

  def setup
    @clock = Clock.new(NOW)
    @provider = ProviderFlow.new_provider(clock: @clock, key: RSA_KEY)
    @key_set = Boto::Oidc::KeySet.new(http: ProviderFlow::Http.new(@provider), jwks_uri: "#{ISSUER}/jwks",
                                      clock: @clock, refresh_interval: INTERVAL)
    @key_set.refresh!
  end

  def test_accepts_the_token_the_provider_issued
    claims = check(issue)

    assert_equal "ana", claims["sub"]
    assert_equal ProviderFlow::CLIENT_ID, claims["aud"]
  end

  def test_wrong_issuer_is_refused
    assert_refused(issue(iss: "https://evil.test"), /issuer/)
  end

  def test_wrong_audience_is_refused
    assert_refused(issue(aud: "other-app"), /audience/)
  end

  def test_several_audiences_need_azp_to_be_the_client
    assert_refused(issue(aud: [ProviderFlow::CLIENT_ID, "other-app"]), /azp/)
    assert_refused(issue(aud: [ProviderFlow::CLIENT_ID, "other-app"], azp: "other-app"), /azp/)
    assert_equal [ProviderFlow::CLIENT_ID, "other-app"], check(issue(aud: [ProviderFlow::CLIENT_ID, "other-app"],
                                                                     azp: ProviderFlow::CLIENT_ID))["aud"]
  end

  def test_several_audiences_without_azp_pass_when_check_azp_is_off
    token = issue(aud: [ProviderFlow::CLIENT_ID, "other-app"])

    assert check(token, check_azp: false)
  end

  def test_azp_of_another_client_is_refused_even_with_one_audience
    assert_refused(issue(azp: "other-app"), /azp/)
  end

  def test_expired_token_is_refused_and_leeway_is_allowed
    assert_refused(issue(exp: NOW - 31), /expired/)
    assert check(issue(exp: NOW - 30))
  end

  def test_nbf_in_the_future_is_refused_beyond_leeway
    assert_refused(issue(nbf: NOW + 31), /nbf/)
    assert check(issue(nbf: NOW + 30))
  end

  def test_iat_in_the_future_is_refused_beyond_leeway
    assert_refused(issue(iat: NOW + 31), /iat/)
    assert check(issue(iat: NOW + 30))
  end

  def test_missing_exp_or_iat_is_refused
    assert_refused(issue(exp: nil), /exp/)
    assert_refused(issue(iat: nil), /iat/)
  end

  def test_nonce_must_match_the_one_sent
    assert_refused(issue(nonce: "other"), /nonce/)
    assert_refused(issue(nonce: nil), /nonce/)
  end

  def test_nil_nonce_skips_the_check
    assert check(issue(nonce: "anything"), nonce: nil)
  end

  def test_max_age_refuses_an_old_authentication
    assert_refused(issue(auth_time: NOW - 120), /max_age/, max_age: 60)
    assert check(issue(auth_time: NOW - 80), max_age: 60)
  end

  def test_max_age_requires_auth_time
    assert_refused(issue(auth_time: nil), /auth_time/, max_age: 60)
  end

  def test_auth_time_required_without_max_age_refuses_a_missing_auth_time
    assert_refused(issue(auth_time: nil), /auth_time/, auth_time_required: true)
  end

  def test_required_claim_must_be_present_and_accepted
    map = Boto::Oidc::ClaimMap.new(require_claims: { "hd" => "loja.com" })

    assert_refused(issue, /hd/, claim_map: map)
    assert_refused(issue(hd: "gmail.com"), /hd/, claim_map: map)
    assert check(issue(hd: "loja.com"), claim_map: map)
  end

  def test_hs256_signed_with_the_public_key_is_refused
    public_pem = @provider.signing_key.public_key.to_pem
    token = issue(alg: "HS256", key: public_pem)

    assert_refused(token, /algorithm/)
  end

  def test_none_algorithm_is_refused
    assert_refused(issue(alg: "none", key: nil), /algorithm/)
  end

  def test_unknown_kid_is_refused_while_the_refresh_interval_runs
    assert_refused(issue(kid: "ghost"), /signing key/)
  end

  def test_key_rotated_at_the_provider_is_accepted_after_the_refresh
    @provider.rotate_keys!(key: OpenSSL::PKey::RSA.new(2048))
    token = issue
    assert_refused(token, /signing key/)

    @clock.now += INTERVAL + 1
    assert check(token)
  end

  def test_malformed_token_is_refused
    assert_refused("not-a-jwt", /malformed/)
  end

  def test_tampered_payload_is_refused
    header, _payload, signature = issue.split(".")
    forged = JWT::Base64.url_encode(JSON.generate("iss" => ISSUER, "sub" => "admin", "exp" => NOW + 60))

    assert_refused([header, forged, signature].join("."), /signature/)
  end

  def test_error_message_never_carries_the_token
    token = issue(iss: "https://evil.test")
    error = assert_raises(Boto::OAuth2::LoginError) { check(token) }

    refute_includes error.message, token.split(".").last
  end

  def test_constructor_refuses_none_and_hmac_algorithms
    %w[none NONE HS256 hs512].each do |algorithm|
      error = assert_raises(ArgumentError) { verifier(algorithms: ["RS256", algorithm]) }
      assert_match(/refused/, error.message)
    end
  end

  def test_constructor_accepts_the_asymmetric_algorithms
    assert verifier(algorithms: %w[RS256 PS256 ES384 EdDSA])
  end

  def test_constructor_refuses_empty_algorithms
    assert_raises(ArgumentError) { verifier(algorithms: []) }
  end

  def test_token_without_kid_is_accepted_with_a_single_signing_key_without_kid
    @key_set = key_set(jwk(RSA_KEY, "only").except("kid"))

    assert check(issue(kid: nil))
  end

  def test_token_without_kid_is_accepted_with_a_single_signing_key_with_kid
    @key_set = key_set(jwk(RSA_KEY, "only"))

    assert check(issue(kid: nil))
  end

  def test_token_without_kid_is_refused_with_several_signing_keys
    @key_set = key_set(jwk(RSA_KEY, "a"), jwk(RSA_KEY, "b"))

    assert_refused(issue(kid: nil), /signing key/)
  end

  def test_token_without_kid_does_not_ask_the_provider_again
    http = JwksFixtures::FakeHttp.new(jwks_reply(jwk(RSA_KEY, "a"), jwk(RSA_KEY, "b")))
    @key_set = key_set_over(http)
    @clock.now += INTERVAL + 1

    assert_refused(issue(kid: nil), /signing key/)
    assert_equal 1, http.calls
  end

  private

  def key_set(*keys) = key_set_over(JwksFixtures::FakeHttp.new(jwks_reply(*keys)))

  def key_set_over(http)
    Boto::Oidc::KeySet.new(http: http, jwks_uri: "#{ISSUER}/jwks", clock: @clock, refresh_interval: INTERVAL)
                      .tap(&:refresh!)
  end

  def issue(nonce: NONCE, **wrong)
    @provider.next_id_token(**wrong)
    ProviderFlow.issue_id_token(@provider, nonce: nonce)
  end

  def verifier(**)
    Boto::Oidc::IdToken.new(key_set: @key_set, issuer_check: Boto::Oidc::IssuerCheck.new(issuer: ISSUER),
                            audience: ProviderFlow::CLIENT_ID, clock: @clock, **)
  end

  def check(token, nonce: NONCE, auth_time_required: false, **)
    verifier(**).verify(token, nonce: nonce, auth_time_required: auth_time_required)
  end

  def assert_refused(token, pattern, **)
    error = assert_raises(Boto::OAuth2::LoginError) { check(token, **) }
    assert_match(pattern, error.message)
  end
end
