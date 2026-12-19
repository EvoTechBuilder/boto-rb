# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/provider_config_helpers"
require_relative "../../../support/rack_client_factory"

class ProviderConfigBuildAndLoadTest < Minitest::Test
  include ProviderConfigHelpers

  FAKE = Boto::Oidc::Testing::FakeProvider
  SECRET = "client-secret-value"

  class GithubProfile < Boto::OAuth2::Profile
    issuer "https://github.com"
    hosts "api.github.com"

    def call(_token) = { subject: "1" }
  end

  OAUTH2 = {
    oauth2: { authorize_url: "https://github.com/login/oauth/authorize",
              token_url: "https://github.com/login/oauth/access_token", profile: GithubProfile },
    client_id: "app", client_secret: SECRET
  }.freeze

  def provider
    @provider ||= FAKE.new(client_id: "pedidos", client_secret: SECRET, redirect_uri: REDIRECT_URI)
  end

  def test_a_provider_with_an_issuer_is_an_oidc_config
    assert_kind_of Boto::Oidc::ProviderConfig, build_config
  end

  def test_a_provider_with_oauth2_is_delegated_to_the_oauth2_config
    config = Boto::Oidc::ProviderConfig.build(provider: :github, options: OAUTH2, default_redirect_uri: REDIRECT_URI)

    assert_kind_of Boto::OAuth2::ProviderConfig, config
  end

  def test_load_reads_the_discovery_and_builds_the_flow
    config = build_config(issuer: FAKE::ISSUER, client_id: "pedidos")
    loaded = config.load!(client_factory: RackClientFactory.for(provider))

    assert_equal "#{FAKE::ISSUER}#{FAKE::AUTHORIZE_PATH}", loaded.document.authorization_endpoint
    assert_equal "#{FAKE::ISSUER}#{FAKE::TOKEN_PATH}", loaded.document.token_endpoint
    assert_equal "#{FAKE::ISSUER}#{FAKE::JWKS_PATH}", loaded.document.jwks_uri
    assert_kind_of Boto::OAuth2::Authorization, loaded.authorization
    assert_kind_of Boto::OAuth2::TokenRequest, loaded.token_request
    assert_kind_of Boto::Oidc::KeySet, loaded.key_set
    assert_kind_of Boto::Oidc::IdToken, loaded.id_token
    assert_kind_of Boto::Oidc::ClaimMap, loaded.claim_map
    assert_kind_of Boto::Oidc::IssuerCheck, loaded.issuer_check
  end

  # The conformance suite's kid-absent-single-jwks: the first login of a process has a token without kid, which
  # never refreshes the keys, so the load must have read them already.
  def test_load_reads_the_jwks_so_a_token_without_kid_finds_its_key
    provider.omit_kids!
    loaded = build_config(issuer: FAKE::ISSUER, client_id: "pedidos")
             .load!(client_factory: RackClientFactory.for(provider))

    assert_kind_of OpenSSL::PKey::RSA, loaded.key_set.single_key("RS256")
  end

  def test_the_authorization_url_is_the_discovered_one_with_openid
    loaded = build_config(issuer: FAKE::ISSUER, client_id: "pedidos")
             .load!(client_factory: RackClientFactory.for(provider))
    url = loaded.authorization.start({}).to_s

    assert url.start_with?("#{FAKE::ISSUER}#{FAKE::AUTHORIZE_PATH}")
    assert_includes url, "openid"
  end

  HMAC_SECRET = "h" * 32

  def hmac_token(claims = {}, secret: HMAC_SECRET)
    now = Time.now.to_i
    payload = { "iss" => FAKE::ISSUER, "aud" => "pedidos", "sub" => "ana", "iat" => now, "exp" => now + 300 }
    JWT.encode(payload.merge(claims), secret, "HS256")
  end

  def loaded_hmac(**)
    build_config(issuer: FAKE::ISSUER, client_id: "pedidos", client_secret: HMAC_SECRET, algorithms: %w[HS256],
                 **).load!(client_factory: RackClientFactory.for(provider))
  end

  def test_an_hs256_id_token_verifies_with_a_long_client_secret
    claims = loaded_hmac.id_token.verify(hmac_token, nonce: nil)

    assert_equal "ana", claims["sub"]
  end

  def test_an_hs256_id_token_signed_with_another_secret_is_refused
    token = hmac_token({}, secret: "x" * 32)

    assert_raises(Boto::OAuth2::LoginError) { loaded_hmac.id_token.verify(token, nonce: nil) }
  end

  def test_trusted_audiences_reach_the_id_token
    token = hmac_token({ "aud" => %w[pedidos api-externa], "azp" => "pedidos" })

    assert_raises(Boto::OAuth2::LoginError) { loaded_hmac.id_token.verify(token, nonce: nil) }
    claims = loaded_hmac(trusted_audiences: %w[api-externa]).id_token.verify(token, nonce: nil)
    assert_equal "ana", claims["sub"]
  end

  # The boot cannot measure a lambda secret; the load does, and its error names the length but never the secret.
  def test_a_short_lambda_client_secret_fails_the_load_without_its_value
    config = build_config(issuer: FAKE::ISSUER, client_id: "pedidos", client_secret: -> { "short-value" },
                          algorithms: %w[HS256])
    error = assert_raises(ArgumentError) { config.load!(client_factory: RackClientFactory.for(provider)) }

    assert_includes error.message, "needs a client_secret of at least 32 bytes"
    refute_includes error.message, "short-value"
  end
end
