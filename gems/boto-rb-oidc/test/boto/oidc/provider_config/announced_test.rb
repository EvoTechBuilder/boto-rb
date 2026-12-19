# frozen_string_literal: true

require "openssl"
require "test_helper"
require_relative "../../../support/provider_config_helpers"
require_relative "../../../support/rack_client_factory"
require_relative "../../../support/discovery_app"

class ProviderConfigAnnouncedTest < Minitest::Test
  include ProviderConfigHelpers

  KEY = OpenSSL::PKey::RSA.new(2048)
  PRIVATE_KEY = -> { KEY }

  # Loads the configuration against a discovery that announces exactly the given metadata.
  def load_with(options = {}, announced = {})
    metadata = DiscoveryApp.metadata(**announced)
    build_config(options).load!(client_factory: RackClientFactory.for(DiscoveryApp.app(metadata)))
  end

  # --- token_auth ---

  def test_token_auth_without_a_list_keeps_the_static_fallback
    assert_equal :client_secret_basic, load_with.token_auth
    assert_equal :private_key_jwt, load_with({ client_secret: nil, private_key: PRIVATE_KEY }).token_auth
    assert_equal :none, load_with({ client_secret: nil }).token_auth
  end

  def test_token_auth_takes_the_only_announced_method_that_fits
    announced = { token_endpoint_auth_methods_supported: %w[client_secret_post] }

    assert_equal :client_secret_post, load_with({}, announced).token_auth
  end

  def test_token_auth_prefers_basic_over_post
    announced = { token_endpoint_auth_methods_supported: %w[client_secret_post client_secret_basic] }

    assert_equal :client_secret_basic, load_with({}, announced).token_auth
  end

  def test_token_auth_prefers_private_key_jwt_when_a_key_is_given_and_announced
    announced = { token_endpoint_auth_methods_supported: %w[client_secret_basic private_key_jwt] }

    assert_equal :private_key_jwt, load_with({ private_key: PRIVATE_KEY }, announced).token_auth
  end

  def test_token_auth_skips_private_key_jwt_when_it_is_not_announced
    announced = { token_endpoint_auth_methods_supported: %w[client_secret_basic] }

    assert_equal :client_secret_basic, load_with({ private_key: PRIVATE_KEY }, announced).token_auth
  end

  def test_token_auth_is_none_when_only_none_is_announced
    announced = { token_endpoint_auth_methods_supported: %w[none] }

    assert_equal :none, load_with({ client_secret: nil }, announced).token_auth
  end

  def test_token_auth_takes_client_secret_jwt_when_it_is_the_only_one_announced
    announced = { token_endpoint_auth_methods_supported: %w[client_secret_jwt] }

    assert_equal :client_secret_jwt, load_with({ client_secret: "s" * 32 }, announced).token_auth
  end

  # client_secret_jwt comes last, so a provider that also announces the basic or post method keeps that choice.
  def test_token_auth_prefers_client_secret_post_over_client_secret_jwt
    announced = { token_endpoint_auth_methods_supported: %w[client_secret_jwt client_secret_post] }

    assert_equal :client_secret_post, load_with({ client_secret: "s" * 32 }, announced).token_auth
  end

  def test_token_auth_with_no_usable_announced_method_fails_at_start
    announced = { token_endpoint_auth_methods_supported: %w[client_secret_basic] }

    error = assert_raises(Boto::Oidc::DiscoveryError) { load_with({ client_secret: nil }, announced) }
    refute_includes error.message, "client-secret-value"
  end

  def test_an_explicit_token_auth_wins_over_the_list
    announced = { token_endpoint_auth_methods_supported: %w[client_secret_basic] }

    assert_equal :client_secret_post, load_with({ token_auth: :client_secret_post }, announced).token_auth
  end

  # --- algorithms ---

  def test_algorithms_without_a_list_are_rs256
    assert_equal %w[RS256], load_with.algorithms
  end

  def test_algorithms_keep_only_the_asymmetric_ones_announced
    announced = { id_token_signing_alg_values_supported: %w[RS256 HS256 none ES256 PS384] }

    assert_equal %w[RS256 ES256 PS384], load_with({}, announced).algorithms
  end

  def test_algorithms_with_only_refused_ones_announced_fall_back_to_rs256
    announced = { id_token_signing_alg_values_supported: %w[HS256 none] }

    assert_equal %w[RS256], load_with({}, announced).algorithms
  end

  def test_explicit_algorithms_win_over_the_list
    announced = { id_token_signing_alg_values_supported: %w[RS256 ES256] }

    assert_equal %w[ES256], load_with({ algorithms: %w[ES256] }, announced).algorithms
  end

  # --- require_iss_param ---

  def test_require_iss_param_follows_the_provider_when_left_out
    assert load_with({}, authorization_response_iss_parameter_supported: true).require_iss_param
    refute load_with({}, authorization_response_iss_parameter_supported: false).require_iss_param
    refute load_with.require_iss_param
  end

  def test_require_iss_param_explicit_value_wins
    assert load_with({ require_iss_param: true }).require_iss_param
    refute load_with({ require_iss_param: false },
                     authorization_response_iss_parameter_supported: true).require_iss_param
  end

  def test_leaving_require_iss_param_out_is_not_weakened
    assert_empty build_config.weakened_options
  end

  def test_an_explicit_false_require_iss_param_is_weakened
    assert_equal [:require_iss_param], build_config(require_iss_param: false).weakened_options.map(&:option)
  end
end
