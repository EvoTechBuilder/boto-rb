# frozen_string_literal: true

require "test_helper"
require_relative "../../support/login_helpers"

class LoginTest < Minitest::Test
  include LoginHelpers

  FAKE = Boto::Oidc::Testing::FakeProvider
  SESSION_KEY = "boto.oauth2"
  LOGIN_ERROR = Boto::OAuth2::LoginError

  def setup
    @provider = ProviderFlow.new_provider
    @session = {}
  end

  def test_the_login_builds_the_identity_from_the_id_token
    identity = log_in(oidc_login(@provider), @session, @provider, return_to: "/pedidos")

    assert_equal PROVIDER, identity.provider
    assert_equal FAKE::ISSUER, identity.issuer
    assert_equal FAKE::SUBJECT, identity.subject
    assert_equal FAKE::SUBJECT, identity.claims["sub"]
    assert_equal "/pedidos", identity.return_to
  end

  def test_the_callback_works_once
    login = oidc_login(@provider)
    params = callback_params(login, @session, @provider)
    login.complete(@session, params)

    assert_raises(LOGIN_ERROR) { login.complete(@session, params) }
  end

  def test_the_redirect_carries_a_fresh_nonce_kept_in_the_session
    login = oidc_login(@provider)
    nonce = nonce_in(login.authorization_url(@session))

    assert_equal nonce, @session[SESSION_KEY]["extra_state"]["nonce"]
    refute_equal nonce, nonce_in(login.authorization_url({}))
  end

  def test_a_wrong_nonce_in_the_id_token_is_refused
    @provider.next_id_token(nonce: "outro")
    error = assert_raises(LOGIN_ERROR) { log_in(oidc_login(@provider), @session, @provider) }

    assert_includes error.message, "nonce does not match"
  end

  def test_nonce_false_sends_no_nonce_and_checks_none
    login = oidc_login(@provider, options: { nonce: false })
    identity = log_in(login, @session, @provider)

    assert_equal FAKE::SUBJECT, identity.subject
    refute_includes login.authorization_url({}).to_s, "nonce"
  end

  def test_a_callback_without_iss_is_refused_when_the_provider_requires_it
    login = oidc_login(@provider, config: { require_iss_param: true }, options: { issuer: FAKE::ISSUER })
    error = assert_raises(LOGIN_ERROR) { log_in(login, @session, @provider) }

    assert_includes error.message, "no iss"
  end

  def test_a_callback_with_another_iss_is_refused_and_ends_the_login
    login = oidc_login(@provider, config: { require_iss_param: true }, options: { issuer: FAKE::ISSUER })
    params = callback_params(login, @session, @provider)
    assert_raises(LOGIN_ERROR) { login.complete(@session, params.merge("iss" => "https://evil.test")) }

    assert_empty @session
    assert_raises(LOGIN_ERROR) { login.complete(@session, params.merge("iss" => FAKE::ISSUER)) }
  end

  def test_a_callback_with_the_issuer_is_accepted_when_required
    login = oidc_login(@provider, config: { require_iss_param: true }, options: { issuer: FAKE::ISSUER })
    params = callback_params(login, @session, @provider).merge("iss" => FAKE::ISSUER)

    assert_equal FAKE::SUBJECT, login.complete(@session, params).subject
  end

  def test_tokens_are_left_out_without_keep_tokens
    assert_nil log_in(oidc_login(@provider), @session, @provider).tokens
  end

  def test_keep_tokens_keeps_the_provider_tokens
    identity = log_in(oidc_login(@provider, options: { keep_tokens: true }), @session, @provider)

    refute_nil identity.tokens[:access_token]
    refute_nil identity.tokens[:id_token]
    assert_includes identity.tokens, :refresh_token
    assert_nil identity.tokens[:refresh_token]
  end

  def test_a_provider_that_sends_no_id_token_is_refused
    app = WithoutIdToken.new(@provider)
    error = assert_raises(LOGIN_ERROR) { log_in(oidc_login(app), @session, app) }

    assert_includes error.message, "no id_token"
  end

  def test_response_mode_form_post_is_asked_and_the_body_completes_the_login
    login = oidc_login(@provider, config: { response_mode: :form_post })

    assert_includes login.authorization_url(@session).to_s, "response_mode=form_post"
    identity = login.complete(@session, callback_params(login, @session, @provider))
    assert_equal FAKE::SUBJECT, identity.subject
  end

  def test_max_age_is_sent_and_an_old_or_missing_auth_time_is_refused
    login = oidc_login(@provider, config: { max_age: 300 }, options: { max_age: 300 })
    url = login.authorization_url(@session).to_s
    assert_includes url, "max_age=300"

    @provider.next_id_token(auth_time: nil)
    assert_raises(LOGIN_ERROR) { log_in(login, @session, @provider) }

    @provider.next_id_token(auth_time: Time.now.to_i - 3600)
    assert_raises(LOGIN_ERROR) { log_in(login, @session, @provider) }
  end

  def test_userinfo_without_an_http_client_is_refused_at_boot
    assert_raises(ArgumentError) { oidc_login(@provider, options: { userinfo: true }) }
  end

  def test_an_unknown_login_option_is_refused
    assert_raises(ArgumentError) { oidc_login(@provider, options: { nonce_size: 16 }) }
  end

  private

  def nonce_in(url) = Rack::Utils.parse_query(URI(url.to_s).query).fetch("nonce")
end
