# frozen_string_literal: true

require "test_helper"
require_relative "../../support/resource_server_fixtures"

class Boto::Authentication::OidcTest < Minitest::Test
  include ResourceServerFixtures

  REQUEST_COUNT = 10
  ROTATED_KID = "rsa-2"
  ROTATED_KEY = OpenSSL::PKey::RSA.new(2048)

  def setup
    @http = routed_http
  end

  # The provider rotates: the JWKS now has the old key and a new one under ROTATED_KID.
  def publish_rotated_key
    keys = [jwk_for(JwksFixtures::RSA_KEY, 1), JwksFixtures.jwk(ROTATED_KEY, ROTATED_KID)]
    @http.publish(JWKS_URL, jwks_reply(*keys))
  end

  def strategy(**)
    Boto::Authentication::Oidc.new(issuer: ISSUER, audience: AUDIENCE, jwks_uri: JWKS_URL, http: @http, **)
  end

  def loaded(**)
    strategy(**).load!
  end

  def principal_of(strategy, claims = access_claims)
    strategy.call(bearer_env(sign(claims)))
  end

  def test_valid_access_token_becomes_a_frozen_symbol_principal
    principal = principal_of(loaded)

    assert_equal "ana", principal[:sub]
    assert_equal "orders:read", principal[:scope]
    assert_predicate principal, :frozen?
    assert principal.keys.all?(Symbol)
  end

  def test_token_of_another_api_is_rejected
    assert_nil principal_of(loaded, access_claims(aud: "billing-api"))
  end

  def test_token_with_an_audience_list_that_has_this_api_is_accepted
    assert principal_of(loaded, access_claims(aud: ["billing-api", AUDIENCE]))
  end

  def test_missing_scope_is_rejected
    assert_nil principal_of(loaded(scopes: ["orders:write"]))
  end

  def test_scopes_are_read_from_scope_string_or_scp_list
    strict = loaded(scopes: ["orders:read"])

    assert principal_of(strict, access_claims(scope: nil, scp: ["orders:read"]))
    assert principal_of(strict, access_claims(scope: "profile orders:read"))
  end

  def test_required_claims_must_match_the_value_or_one_of_the_list
    strict = loaded(require_claims: { "tenant" => %w[acme globex] })

    assert_nil principal_of(strict, access_claims)
    assert principal_of(strict, access_claims(tenant: "globex"))
    assert_nil principal_of(strict, access_claims(tenant: "initech"))
  end

  def test_expired_token_is_rejected
    assert_nil principal_of(loaded, access_claims(exp: Time.now.to_i - 3600))
  end

  def test_hs256_signed_with_the_public_key_is_rejected_before_any_lookup
    public_pem = JwksFixtures::RSA_KEY.public_key.to_pem
    token = JWT.encode(access_claims, public_pem, "HS256", { "kid" => KID })
    verifier = loaded
    calls = @http.calls.size

    assert_nil verifier.call(bearer_env(token))
    assert_equal calls, @http.calls.size
  end

  def test_none_algorithm_is_rejected
    token = JWT.encode(access_claims, nil, "none")

    assert_nil loaded.call(bearer_env(token))
  end

  def test_token_without_kid_is_rejected_without_http
    token = JWT.encode(access_claims, JwksFixtures::RSA_KEY, "RS256")
    verifier = loaded
    calls = @http.calls.size

    assert_nil verifier.call(bearer_env(token))
    assert_equal calls, @http.calls.size
  end

  def test_key_of_another_type_under_the_same_kid_is_rejected_not_raised
    @http.publish(JWKS_URL, jwks_reply(JwksFixtures.jwk(JwksFixtures::EC_KEY, "ec-1")))
    token = sign(access_claims, kid: "ec-1")

    assert_nil loaded(jwks_refresh_interval: 0).call(bearer_env(token))
  end

  def test_unknown_kid_refreshes_the_jwks_and_accepts_the_rotated_key
    verifier = loaded(jwks_refresh_interval: 0)
    publish_rotated_key
    rotated = sign(access_claims, key: ROTATED_KEY, kid: ROTATED_KID)

    assert verifier.call(bearer_env(rotated))
    assert_equal 2, @http.calls.count(JWKS_URL)
  end

  def test_unknown_kid_inside_the_refresh_interval_does_not_ask_the_provider_again
    verifier = loaded
    publish_rotated_key
    rotated = sign(access_claims, key: ROTATED_KEY, kid: ROTATED_KID)

    assert_nil verifier.call(bearer_env(rotated))
    assert_nil verifier.call(bearer_env(rotated))
    assert_equal 1, @http.calls.count(JWKS_URL)
  end

  def test_requests_make_no_http_once_the_keys_are_loaded
    verifier = loaded
    calls = @http.calls.size

    REQUEST_COUNT.times { assert principal_of(verifier) }

    assert_equal calls, @http.calls.size
  end

  def test_discovery_gives_the_jwks_uri_at_load
    verifier = strategy(jwks_uri: nil)
    verifier.load!

    assert_equal [DISCOVERY_URL, JWKS_URL], @http.calls
    assert principal_of(verifier)
  end

  def test_load_is_deferred_until_start_so_building_the_app_makes_no_request
    strategy(jwks_uri: nil)

    assert_empty @http.calls
  end

  def test_before_load_every_request_is_refused_without_http
    verifier = strategy

    assert_nil principal_of(verifier)
    assert_empty @http.calls
  end

  def test_issue_is_refused_because_the_provider_signs
    error = assert_raises(ArgumentError) { loaded.issue({ "sub" => "ana" }, expires_in: 60) }

    assert_match(/issues them/, error.message)
  end

  def test_security_scheme_is_openid_connect_with_the_discovery_url
    scheme = strategy(discovery: DISCOVERY_URL).security_scheme

    assert_equal({ "type" => "openIdConnect", "openIdConnectUrl" => DISCOVERY_URL }, scheme)
    assert_predicate scheme, :frozen?
  end

  def test_challenge_carries_the_realm
    assert_equal 'Bearer realm="orders"', strategy(realm: "orders").challenge
  end

  def test_provider_option_resolves_through_the_lookup_and_explicit_options_win
    lookup = ->(name) { { issuer: ISSUER, audience: AUDIENCE, jwks_uri: JWKS_URL } if name == :corp }
    verifier = Boto::Authentication::Oidc.new(provider: :corp, provider_lookup: lookup, http: @http,
                                              audience: "billing-api")
    verifier.load!

    assert_nil principal_of(verifier)
    assert principal_of(verifier, access_claims(aud: "billing-api"))
  end

  def test_provider_name_without_lookup_fails_at_boot
    assert_raises(ArgumentError) { Boto::Authentication::Oidc.new(provider: :corp, audience: AUDIENCE) }
  end

  def test_unknown_provider_name_fails_at_boot
    lookup = ->(_name) {}

    error = assert_raises(ArgumentError) do
      Boto::Authentication::Oidc.new(provider: :nope, provider_lookup: lookup, audience: AUDIENCE)
    end
    assert_match(/unknown OIDC provider/, error.message)
  end

  def test_audience_is_required_and_must_not_be_empty
    assert_raises(ArgumentError) { Boto::Authentication::Oidc.new(issuer: ISSUER, jwks_uri: JWKS_URL) }
    assert_raises(ArgumentError) { strategy(audience: "") }
    assert_raises(ArgumentError) { strategy(audience: []) }
  end

  def test_algorithms_must_be_asymmetric
    assert_raises(ArgumentError) { strategy(algorithms: ["HS256"]) }
    assert_raises(ArgumentError) { strategy(algorithms: ["none"]) }
    assert_raises(ArgumentError) { strategy(algorithms: []) }
    assert_raises(ArgumentError) { strategy(algorithms: [256]) }
  end

  def test_leeway_timeout_and_refresh_interval_must_be_numbers_not_negative
    assert_raises(ArgumentError) { strategy(leeway: -1) }
    assert_raises(ArgumentError) { strategy(timeout: "5") }
    assert_raises(ArgumentError) { strategy(jwks_refresh_interval: -1) }
  end

  def test_scopes_must_be_a_list_of_strings
    assert_raises(ArgumentError) { strategy(scopes: "orders:read") }
  end

  def test_unknown_option_fails_at_boot
    assert_raises(ArgumentError) { strategy(secret: "nope") }
  end

  def test_discovery_false_without_jwks_uri_fails_at_boot
    error = assert_raises(ArgumentError) do
      Boto::Authentication::Oidc.new(issuer: ISSUER, audience: AUDIENCE, discovery: false)
    end
    assert_match(/jwks_uri/, error.message)
  end

  def test_issuer_template_needs_jwks_uri_and_a_discovery_url
    template = "https://login.example.com/{tenantid}/v2.0"
    assert_raises(ArgumentError) { Boto::Authentication::Oidc.new(issuer_template: template, audience: AUDIENCE) }
    assert_raises(ArgumentError) do
      Boto::Authentication::Oidc.new(issuer_template: template, audience: AUDIENCE, jwks_uri: JWKS_URL)
    end
  end

  def test_insecure_urls_are_refused_at_boot_unless_allowed
    assert_raises(ArgumentError) { strategy(jwks_uri: "http://sso.example.com/jwks") }
    assert_raises(ArgumentError) { strategy(discovery: "not a url") }
  end
end
