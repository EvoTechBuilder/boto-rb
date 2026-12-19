# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/provider_config_helpers"

class ProviderConfigChecksTest < Minitest::Test
  include ProviderConfigHelpers

  HTTP_ISSUER = "http://sso.example.com"

  def test_client_id_and_redirect_uri_are_required
    assert_refused("client_id is required", client_id: nil)
    error = assert_raises(ArgumentError) do
      Boto::Oidc::ProviderConfig.build(provider: :corp, options: BASE, env_name: "production")
    end
    assert_includes error.message, "redirect_uri is required"
  end

  def test_issuer_or_issuer_template_is_required
    assert_refused("issuer or issuer_template is required", issuer: nil)
  end

  def test_issuer_and_issuer_template_cannot_both_be_set
    assert_refused("not both", issuer_template: TEMPLATE, discovery: TEMPLATE_DISCOVERY)
  end

  def test_issuer_template_needs_a_discovery_url
    assert_refused("issuer_template needs a discovery URL", { issuer: nil, issuer_template: TEMPLATE })
    assert_refused("issuer_template needs a discovery URL",
                   { issuer: nil, issuer_template: TEMPLATE, discovery: false })
  end

  def test_issuer_template_with_a_discovery_url_is_accepted
    config = build_config({ issuer: nil, issuer_template: TEMPLATE, discovery: TEMPLATE_DISCOVERY })

    assert_equal TEMPLATE, config.option(:issuer_template)
  end

  def test_tenants_only_apply_to_issuer_template
    assert_refused("tenants only applies to issuer_template", tenants: %w[abc])
  end

  def test_tenants_must_be_a_list_of_tenant_ids
    assert_refused("tenants must be",
                   { issuer: nil, issuer_template: TEMPLATE, discovery: TEMPLATE_DISCOVERY, tenants: [""] })
  end

  def test_unknown_option_is_named_and_refused
    assert_refused("unknown option tokn", tokn: "x")
  end

  def test_response_type_is_refused_with_its_reason
    assert_refused("response_type is refused: only the code flow exists", response_type: "id_token")
  end

  def test_params_cannot_set_what_the_flow_writes
    %w[state nonce code_challenge redirect_uri client_id code response_type].each do |name|
      assert_refused("params cannot set #{name}", params: { name => "x" })
    end
  end

  def test_token_params_cannot_set_what_the_token_request_writes
    assert_refused("token_params cannot set client_id", token_params: { client_id: "x" })
    assert_refused("token_params cannot set code_verifier", token_params: { "code_verifier" => "x" })
  end

  def test_algorithms_refuse_none
    error = assert_refused("algorithms refuses 1 value(s)", algorithms: %w[none])
    refute_includes error.message, "none"
  end

  def test_asymmetric_algorithms_are_accepted
    assert_equal %w[PS256 EdDSA], build_config(algorithms: %w[PS256 EdDSA]).option(:algorithms)
  end

  def test_hmac_algorithms_need_a_client_secret
    assert_refused("algorithms HS256 needs client_secret", algorithms: %w[HS256], client_secret: nil)
  end

  def test_a_short_literal_client_secret_is_refused_without_its_value
    error = assert_refused("algorithms HS256 needs a client_secret of at least 32 bytes", algorithms: %w[HS256])
    refute_includes error.message, "client-secret-value"
    assert_refused("algorithms HS512 needs a client_secret of at least 64 bytes",
                   algorithms: %w[HS512], client_secret: "s" * 48)
  end

  def test_a_long_literal_client_secret_accepts_hmac_algorithms
    config = build_config(algorithms: %w[HS256 RS256], client_secret: "s" * 32)

    assert_equal %w[HS256 RS256], config.option(:algorithms)
  end

  # The length of a lambda secret is only known at load, so the boot accepts it and IdToken checks it then.
  def test_a_lambda_client_secret_is_not_measured_at_boot
    assert_kind_of Boto::Oidc::ProviderConfig, build_config(algorithms: %w[HS256], client_secret: -> { "short" })
  end

  def test_client_secret_jwt_needs_a_client_secret
    assert_refused("client_secret_jwt needs client_secret", client_secret: nil, token_auth: :client_secret_jwt)
  end

  def test_trusted_audiences_must_be_a_list_of_strings
    assert_refused("trusted_audiences has an invalid value", trusted_audiences: "api.example.com")
    assert_refused("trusted_audiences has an invalid value", trusted_audiences: [1])
  end

  def test_claims_request_is_validated_when_built
    assert_refused("claims_request has an invalid value", claims_request: "acr")
    assert_refused("claims_request other: unknown member", claims_request: { other: {} })
    assert_refused("claims_request id_token: must be a Hash", claims_request: { id_token: nil })
  end

  def test_pkce_must_be_s256_plain_or_false
    assert_refused("pkce has an invalid value", pkce: :s512)
  end

  def test_response_mode_must_be_query_or_form_post
    assert_refused("response_mode has an invalid value", response_mode: :fragment)
  end

  def test_scopes_must_be_a_list_of_names
    assert_refused("scopes has an invalid value", scopes: "email")
  end

  def test_leeway_must_be_a_whole_number_of_seconds
    assert_refused("leeway has an invalid value", leeway: -1)
    assert_refused("leeway has an invalid value", leeway: 1.5)
  end

  def test_max_age_and_check_azp_and_nonce_are_typed
    assert_refused("max_age has an invalid value", max_age: "300")
    assert_refused("check_azp has an invalid value", check_azp: "no")
    assert_refused("nonce has an invalid value", nonce: "yes")
  end

  def test_allow_http_must_be_true_false_or_left_out
    assert_refused("allow_http has an invalid value", allow_http: "yes")
  end

  def test_token_auth_must_be_a_known_method
    assert_refused("token_auth has an invalid value", token_auth: :bogus)
  end

  def test_client_secret_basic_needs_a_secret
    assert_refused("client_secret_basic needs client_secret", client_secret: nil, token_auth: :client_secret_basic)
  end

  def test_private_key_jwt_needs_a_private_key
    assert_refused("private_key_jwt needs private_key", token_auth: :private_key_jwt)
  end

  def test_discovery_false_needs_the_three_endpoints
    assert_refused("discovery: false needs authorization_endpoint, token_endpoint, jwks_uri", discovery: false)
    config = build_config(discovery: false, authorization_endpoint: "#{ISSUER}/authorize",
                          token_endpoint: "#{ISSUER}/token", jwks_uri: "#{ISSUER}/jwks")

    refute config.option(:discovery)
  end

  def test_endpoints_must_use_https_outside_development
    assert_refused("token_endpoint must use https", token_endpoint: "http://sso.example.com/token")
    assert_refused("discovery must use https", issuer: HTTP_ISSUER)
  end

  def test_plain_http_endpoints_are_accepted_in_development
    config = build_config({ token_endpoint: "http://localhost:8080/token" }, "development")

    assert_equal "http://localhost:8080/token", config.option(:token_endpoint)
  end

  def test_urls_must_be_absolute
    assert_refused("redirect_uri must be an absolute URL", redirect_uri: "/callback")
  end

  def test_claims_and_require_claims_are_checked_when_built
    assert_refused("claims: unknown field", claims: { nope: "x" })
    assert_refused("require_claims: hd needs a value", require_claims: { hd: [] })
  end

  def test_a_refused_value_never_appears_in_the_message
    error = assert_refused("client_secret has an invalid value", client_secret: 987_654)

    refute_includes error.message, "987654"
  end
end
