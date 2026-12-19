# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/provider_config_helpers"

class ProviderConfigWeakeningTest < Minitest::Test
  include ProviderConfigHelpers

  WEAKENED = {
    pkce: false,
    nonce: false,
    check_azp: false,
    require_iss_param: false,
    response_mode: :form_post,
    keep_tokens: true,
    leeway: 301,
    state_ttl: 3_601
  }.freeze

  def weakened(options, env_name = "production")
    build_config(options, env_name).weakened_options.map(&:option)
  end

  def test_the_defaults_weaken_nothing
    assert_empty build_config.weakened_options
  end

  WEAKENED.each do |name, value|
    define_method("test_#{name}_is_listed_as_weakened") do
      assert_includes weakened(name => value), name
    end
  end

  def test_pkce_plain_is_listed_as_weakened
    assert_includes weakened(pkce: :plain), :pkce
  end

  def test_allow_http_is_weakened_only_outside_development
    assert_includes weakened({ allow_http: true }, "production"), :allow_http
    refute_includes weakened({ allow_http: true }, "development"), :allow_http
  end

  def test_leeway_and_state_ttl_at_the_limit_are_not_weakened
    assert_empty weakened(leeway: 300, state_ttl: 3_600)
  end

  def test_issuer_template_without_tenants_is_weakened
    options = { issuer: nil, issuer_template: TEMPLATE, discovery: TEMPLATE_DISCOVERY }

    assert_includes weakened(options), :tenants
    refute_includes weakened(options.merge(tenants: %w[0c9e])), :tenants
  end

  def test_hmac_algorithms_are_listed_as_weakened
    assert_includes weakened(algorithms: %w[HS256], client_secret: "s" * 32), :algorithms
  end

  def test_asymmetric_algorithms_are_not_weakened
    refute_includes weakened(algorithms: %w[RS256 ES256]), :algorithms
  end

  def test_each_weakening_says_why
    entry = build_config(nonce: false).weakened_options.first

    assert_equal :nonce, entry.option
    assert_equal "an id_token from another login is accepted", entry.reason
  end

  def test_the_list_is_frozen
    weakened = build_config(pkce: false).weakened_options

    assert_predicate weakened, :frozen?
    assert_predicate weakened.first, :frozen?
  end
end
