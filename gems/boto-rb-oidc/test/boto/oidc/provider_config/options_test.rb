# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/provider_config_helpers"

class ProviderConfigOptionsTest < Minitest::Test
  include ProviderConfigHelpers

  PRIVATE_KEY = -> { "pem" }
  ENDPOINT = "https://sso.example.com/oauth"
  # One row per option: its default, then a changed value that the provider keeps. Each becomes one test.
  ROWS = {
    discovery: [nil, "https://sso.example.com/custom/.well-known/openid-configuration"],
    discovery_ttl: [nil, 900],
    authorization_endpoint: [nil, "#{ENDPOINT}/authorize"],
    token_endpoint: [nil, "#{ENDPOINT}/token"],
    userinfo_endpoint: [nil, "#{ENDPOINT}/userinfo"],
    jwks_uri: [nil, "#{ENDPOINT}/jwks"],
    end_session_endpoint: [nil, "#{ENDPOINT}/logout"],
    revocation_endpoint: [nil, "#{ENDPOINT}/revoke"],
    client_secret: [nil, "another-secret"],
    private_key: [nil, PRIVATE_KEY],
    private_key_id: [nil, "key-1"],
    response_mode: %i[query form_post],
    redirect_uri: [ProviderConfigHelpers::REDIRECT_URI, "https://other.example.com/callback"],
    post_logout_redirect_uri: [nil, "https://app.example.com/goodbye"],
    pkce: %i[s256 plain],
    nonce: [true, false],
    state_ttl: [600, 300],
    params: [{}, { prompt: "login" }],
    token_params: [{}, { resource: "https://api.example.com" }],
    leeway: [30, 60],
    max_age: [nil, 300],
    check_azp: [true, false],
    require_iss_param: [nil, true],
    require_claims: [{}, { hd: "loja.com" }],
    claims: [{}, { email: "preferred_username" }],
    claims_request: [nil, { id_token: { auth_time: { essential: true } } }],
    trusted_audiences: [[], ["https://api.example.com"]],
    userinfo: [false, true],
    keep_tokens: [false, true],
    jwks_refresh_interval: [60, 120],
    timeout: [5, 10],
    max_response_size: [1_048_576, 2_048],
    allow_http: [nil, true]
  }.freeze

  ROWS.each do |name, (default, changed)|
    define_method("test_#{name}_has_its_default_and_takes_a_changed_value") do
      assert_option default, build_config(name => nil).option(name)
      assert_option changed, build_config(name => changed).option(name)
    end
  end

  def assert_option(expected, actual)
    expected.nil? ? assert_nil(actual) : assert_equal(expected, actual)
  end

  def test_claims_request_is_exposed_as_a_claims_request_or_nil
    assert_nil build_config.claims_request

    config = build_config(claims_request: { id_token: { auth_time: { essential: true } } })

    assert_kind_of Boto::Oidc::ClaimsRequest, config.claims_request
    assert_predicate config.claims_request, :auth_time_required?
  end

  def test_client_secret_jwt_is_a_token_auth_method
    assert_equal :client_secret_jwt, build_config(token_auth: :client_secret_jwt).option(:token_auth)
  end

  def test_issuer_and_client_id_are_kept_as_given
    config = build_config

    assert_equal ISSUER, config.option(:issuer)
    assert_equal "pedidos", config.option(:client_id)
  end

  # Left to the HTTP client's rule (localhost only in development and test), so the boot never decides it twice.
  def test_allow_http_is_left_to_the_http_client_by_default
    assert_nil build_config({ allow_http: nil }, "development").option(:allow_http)
    assert_nil build_config({ allow_http: nil }, "production").option(:allow_http)
  end

  def test_scopes_always_request_openid_first
    assert_equal %w[openid email profile], build_config.scopes
    assert_equal %w[openid profile], build_config(scopes: %w[profile]).scopes
    assert_equal %w[openid], build_config(scopes: %w[openid openid]).scopes
  end

  def test_every_default_has_a_value_rule
    Boto::Oidc::ProviderConfig::Options::DEFAULTS.each_key do |name|
      assert Boto::Oidc::ProviderConfig::Options::RULES.key?(name), "#{name} has no rule"
    end
  end

  def test_secrets_are_not_shown_by_inspect
    config = build_config

    refute_includes config.inspect, "client-secret-value"
    assert_equal "#<Boto::Oidc::ProviderConfig corp>", config.inspect
  end

  def test_config_and_its_options_are_frozen
    config = build_config

    assert_predicate config, :frozen?
    assert_predicate config.scopes, :frozen?
  end
end
