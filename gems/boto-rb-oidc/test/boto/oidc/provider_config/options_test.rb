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
    userinfo: [false, true],
    keep_tokens: [false, true],
    refresh: [false, true],
    jwks_refresh_interval: [60, 120],
    timeout: [5, 10],
    max_response_size: [1_048_576, 2_048],
    allow_http: [false, true]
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

  def test_issuer_and_client_id_are_kept_as_given
    config = build_config

    assert_equal ISSUER, config.option(:issuer)
    assert_equal "pedidos", config.option(:client_id)
  end

  def test_allow_http_defaults_to_true_only_in_development_and_test
    assert build_config({ allow_http: nil }, "development").option(:allow_http)
    assert build_config({ allow_http: nil }, "test").option(:allow_http)
    refute build_config({ allow_http: nil }, "production").option(:allow_http)
  end

  def test_scopes_always_request_openid_first
    assert_equal %w[openid email profile], build_config.scopes
    assert_equal %w[openid profile], build_config(scopes: %w[profile]).scopes
    assert_equal %w[openid], build_config(scopes: %w[openid openid]).scopes
  end

  def test_token_auth_follows_the_secret_when_left_out
    assert_equal :client_secret_basic, build_config.token_auth
    assert_equal :private_key_jwt, build_config(client_secret: nil, private_key: PRIVATE_KEY).token_auth
    assert_equal :none, build_config(client_secret: nil).token_auth
    assert_equal :client_secret_post, build_config(token_auth: :client_secret_post).token_auth
  end

  def test_algorithms_default_to_rs256_and_take_a_changed_list
    assert_equal %w[RS256], build_config.algorithms
    assert_equal %w[ES256], build_config(algorithms: %w[ES256]).algorithms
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
