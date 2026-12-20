# frozen_string_literal: true

require "test_helper"
require "stringio"
require_relative "../../support/oidc_app_fixtures"

class OidcRevocationTest < Minitest::Test
  include OidcAppFixtures

  REFRESH_TOKEN = "rt-secret-value"

  def setup
    @provider = oidc_provider
    @providers = { OIDC_HOST => @provider }
    @log = StringIO.new
  end

  def test_sign_out_revokes_the_refresh_token_at_the_revocation_endpoint
    plugin = build_plugin(providers: { corp: oidc_options(keep_tokens: true) })
    plugin.start

    sign_out(plugin, signed_in_session)

    assert_equal [REFRESH_TOKEN], @provider.revoked_tokens
  end

  def test_sign_out_clears_the_session_after_revoking
    plugin = build_plugin(providers: { corp: oidc_options(keep_tokens: true) })
    plugin.start
    session = signed_in_session

    sign_out(plugin, session)

    refute session.key?(plugin.session_key)
  end

  def test_without_keep_tokens_nothing_is_revoked
    plugin = build_plugin
    plugin.start

    sign_out(plugin, signed_in_session)

    assert_empty @provider.revoked_tokens
  end

  def test_without_a_revocation_endpoint_nothing_is_called
    plugin = build_plugin(providers: { corp: oidc_options_without_end_session.merge(keep_tokens: true) })
    plugin.start

    sign_out(plugin, signed_in_session)

    assert_empty @provider.revoked_tokens
  end

  def test_a_refused_revocation_does_not_stop_the_logout_and_keeps_the_token_out_of_the_log
    plugin = build_plugin(providers: { corp: oidc_options(keep_tokens: true) })
    plugin.start
    @provider.answer_revocations_with!(500)
    session = signed_in_session

    path = sign_out(plugin, session)

    refute session.key?(plugin.session_key)
    assert_includes path.to_s, "/logout"
    assert_empty @provider.revoked_tokens
    assert_match(/refresh_token was not revoked \(Boto::OAuth2::TokenError\)/, @log.string)
    refute_includes @log.string, REFRESH_TOKEN
  end

  private

  def signed_in_session
    { "boto.oidc" => { "provider" => "corp", "tokens" => { "refresh_token" => REFRESH_TOKEN } } }
  end

  def sign_out(plugin, session)
    Boto::Oidc::Session.new(plugin:, session:).sign_out(provider: :corp)
  end

  def build_plugin(providers: { corp: oidc_options }, **)
    Boto::Plugins::Oidc.new(env_name: "test", providers:, log: @log,
                            client_factory: OidcAppFixtures.client_factory(@providers), **)
  end
end
