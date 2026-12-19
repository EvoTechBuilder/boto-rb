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

  def test_the_authorization_url_is_the_discovered_one_with_openid
    loaded = build_config(issuer: FAKE::ISSUER, client_id: "pedidos")
             .load!(client_factory: RackClientFactory.for(provider))
    url = loaded.authorization.start({}).to_s

    assert url.start_with?("#{FAKE::ISSUER}#{FAKE::AUTHORIZE_PATH}")
    assert_includes url, "openid"
  end
end
