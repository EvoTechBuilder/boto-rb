# frozen_string_literal: true

require "test_helper"
require "stringio"
require_relative "../../support/oidc_app_fixtures"

class OidcPluginTest < Minitest::Test
  include OidcAppFixtures

  def setup
    @switch = Switch.new(false)
    @providers = { OIDC_HOST => oidc_provider, OAUTH2_HOST => oauth2_server }
    @log = StringIO.new
  end

  def test_session_key_and_return_to_default_have_their_defaults
    plugin = build_plugin

    assert_equal "boto.oidc", plugin.session_key
    assert_equal "/", plugin.return_to_default
  end

  def test_providers_must_be_a_hash
    assert_raises(ArgumentError) { build_plugin(providers: [:corp]) }
  end

  def test_an_unknown_provider_option_is_refused_at_configure
    error = assert_raises(ArgumentError) { build_plugin(providers: { corp: oidc_options(nope: 1) }) }

    assert_match(/unknown option nope/, error.message)
  end

  def test_a_return_to_default_that_leaves_the_site_is_refused
    assert_raises(ArgumentError) { build_plugin(return_to_default: "//evil.test") }
  end

  def test_a_blank_session_key_is_refused
    assert_raises(ArgumentError) { build_plugin(session_key: "") }
  end

  def test_rotate_session_must_be_true_or_false
    assert_raises(ArgumentError) { build_plugin(rotate_session: "yes") }
  end

  def test_slots_lists_each_provider_with_its_weakened_options_before_start
    plugin = build_plugin(providers: { corp: oidc_options(pkce: :plain) })

    assert_equal [:corp], plugin.slots.map(&:name)
    assert_equal [:pkce], plugin.slots.first.weakened_options.map(&:option)
  end

  def test_start_warns_each_weakened_option_without_its_value
    plugin = build_plugin(providers: { corp: oidc_options(pkce: :plain) })

    plugin.start

    assert_includes @log.string, "oidc corp: pkce: without S256 PKCE"
    refute_includes @log.string, OIDC_CLIENT_SECRET
  end

  def test_start_warns_when_rotate_session_is_off
    build_plugin(rotate_session: false).start

    assert_includes @log.string, "rotate_session is false"
  end

  def test_a_provider_down_at_start_is_logged_and_the_boot_goes_on
    @switch.down = true
    plugin = build_plugin

    plugin.start

    assert_includes @log.string, "oidc corp: not loaded yet (Boto::OAuth2::Error)"
    refute plugin.health_checks[:oidc].call
  end

  def test_health_is_ok_when_every_provider_is_loaded
    plugin = build_plugin
    plugin.start

    assert plugin.health_checks[:oidc].call
  end

  def test_the_pending_login_waits_under_the_flow_key_of_its_provider
    plugin = build_plugin
    plugin.start
    session = {}

    Boto::Oidc::Session.new(plugin:, session:).authorization_url(:corp)

    assert_equal ["boto.oidc.flow.corp"], session.keys
  end

  def test_sign_in_needs_a_login_completed_in_the_request
    session = Boto::Oidc::Session.new(plugin: build_plugin, session: {})

    error = assert_raises(ArgumentError) { session.sign_in(subject: "ana") }

    assert_match(/complete/, error.message)
  end

  def test_refresh_needs_keep_tokens_for_the_provider
    plugin = build_plugin
    plugin.start
    session = { "boto.oidc" => { "provider" => "corp", "tokens" => { "refresh_token" => "rt" } } }

    assert_raises(Boto::Oidc::RefreshError) { Boto::Oidc::Session.new(plugin:, session:).refresh(:corp) }
  end

  def test_an_unknown_provider_is_not_found
    session = Boto::Oidc::Session.new(plugin: build_plugin, session: {})

    assert_raises(Boto::Error::NotFound) { session.authorization_url(:nope) }
  end

  def test_id_token_hint_session_sends_the_id_token_kept_for_the_signed_in_login
    plugin = build_plugin(providers: { corp: oidc_options(keep_tokens: true) })
    plugin.start
    session = { "boto.oidc" => { "provider" => "corp", "tokens" => { "id_token" => "eyJ.hint.sig" } } }

    url = Boto::Oidc::Session.new(plugin:, session:).authorization_url(:corp, id_token_hint: :session)

    assert_equal "eyJ.hint.sig", Rack::Utils.parse_query(URI(url.to_s).query).fetch("id_token_hint")
  end

  def test_id_token_hint_session_needs_keep_tokens
    plugin = build_plugin
    plugin.start
    session = { "boto.oidc" => { "provider" => "corp", "tokens" => { "id_token" => "eyJ.hint.sig" } } }

    error = assert_raises(ArgumentError) do
      Boto::Oidc::Session.new(plugin:, session:).authorization_url(:corp, id_token_hint: :session)
    end

    assert_match(/keep_tokens/, error.message)
  end

  def test_id_token_hint_session_needs_the_id_token_of_the_signed_in_login
    plugin = build_plugin(providers: { corp: oidc_options(keep_tokens: true) })
    plugin.start

    error = assert_raises(ArgumentError) do
      Boto::Oidc::Session.new(plugin:, session: {}).authorization_url(:corp, id_token_hint: :session)
    end

    assert_match(/id_token/, error.message)
  end

  private

  def build_plugin(providers: { corp: oidc_options }, **)
    Boto::Plugins::Oidc.new(env_name: "test", providers:, log: @log,
                            client_factory: OidcAppFixtures.client_factory(@providers, switch: @switch), **)
  end
end
