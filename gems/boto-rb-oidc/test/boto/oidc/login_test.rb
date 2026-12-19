# frozen_string_literal: true

require "test_helper"
require_relative "../../support/login_helpers"

class LoginTest < Minitest::Test
  include LoginHelpers

  FAKE = Boto::Oidc::Testing::FakeProvider
  SESSION_KEY = "boto.oauth2"
  LOGIN_ERROR = Boto::OAuth2::LoginError
  REQUEST_PARAMS = %w[prompt login_hint acr_values max_age ui_locales].freeze
  ESSENTIAL_ACR = { "id_token" => { "acr" => { "essential" => true, "value" => "urn:mfa" } } }.freeze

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
    refute_nil identity.tokens[:refresh_token]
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

  def test_the_request_parameters_reach_the_provider
    login = oidc_login(@provider)
    send_to_provider(login.authorization_url(@session, prompt: "login", login_hint: "ana@loja.com",
                                                       acr_values: %w[urn:mfa], max_age: 300, ui_locales: %w[pt-BR]))

    assert_equal({ "prompt" => "login", "login_hint" => "ana@loja.com", "acr_values" => "urn:mfa", "max_age" => "300",
                   "ui_locales" => "pt-BR" }, @provider.last_authorization_params.slice(*REQUEST_PARAMS))
  end

  def test_request_scopes_keep_openid
    send_to_provider(oidc_login(@provider).authorization_url(@session, scopes: %w[email offline_access]))

    assert_equal "openid email offline_access", @provider.last_authorization_params["scope"]
  end

  def test_an_unknown_request_parameter_is_refused
    error = assert_raises(ArgumentError) { oidc_login(@provider).authorization_url(@session, nope: "x") }

    assert_includes error.message, "nope"
  end

  def test_the_claims_request_of_the_provider_goes_in_the_redirect_as_json
    login = oidc_login(@provider, config: { claims_request: ESSENTIAL_ACR })
    send_to_provider(login.authorization_url(@session))

    assert_equal ESSENTIAL_ACR, JSON.parse(@provider.last_authorization_params.fetch("claims"))
  end

  def test_the_claims_of_the_request_replace_the_claims_request_of_the_provider
    login = oidc_login(@provider, config: { claims_request: ESSENTIAL_ACR })
    other = { "id_token" => { "email" => nil } }
    send_to_provider(login.authorization_url(@session, claims: other))

    assert_equal other, JSON.parse(@provider.last_authorization_params.fetch("claims"))
  end

  def test_a_max_age_of_the_request_needs_a_recent_auth_time
    login = oidc_login(@provider)
    identity = log_in_with(login, max_age: 300)

    assert_equal FAKE::SUBJECT, identity.subject

    @provider.next_id_token(auth_time: nil)
    assert_raises(LOGIN_ERROR) { log_in_with(login, max_age: 300) }
  end

  def test_an_acr_values_request_accepts_the_acr_asked_and_refuses_another
    login = oidc_login(@provider)
    @provider.next_id_token(acr: "urn:mfa")
    assert_equal FAKE::SUBJECT, log_in_with(login, acr_values: %w[urn:mfa]).subject

    @provider.next_id_token(acr: "urn:basic")
    assert_raises(LOGIN_ERROR) { log_in_with(login, acr_values: %w[urn:mfa]) }
  end

  def test_an_essential_acr_claim_is_checked_against_its_value
    login = oidc_login(@provider)
    @provider.next_id_token(acr: "urn:basic")
    assert_raises(LOGIN_ERROR) { log_in_with(login, claims: ESSENTIAL_ACR) }

    @provider.next_id_token(acr: "urn:mfa")
    assert_equal FAKE::SUBJECT, log_in_with(login, claims: ESSENTIAL_ACR).subject
  end

  def test_an_essential_acr_without_value_requires_an_acr
    login = oidc_login(@provider)
    claims = { "id_token" => { "acr" => { "essential" => true } } }
    @provider.next_id_token(acr: nil)
    assert_raises(LOGIN_ERROR) { log_in_with(login, claims:) }

    @provider.next_id_token(acr: "urn:mfa")
    assert_equal FAKE::SUBJECT, log_in_with(login, claims:).subject
  end

  def test_an_id_token_with_a_wrong_at_hash_is_refused
    login = oidc_login(@provider)
    @provider.next_id_token_at_hash(correct: false)

    assert_raises(LOGIN_ERROR) { log_in(login, @session, @provider) }
  end

  def test_an_id_token_with_the_right_at_hash_is_accepted
    login = oidc_login(@provider)
    @provider.next_id_token_at_hash(correct: true)

    assert_equal FAKE::SUBJECT, log_in(login, @session, @provider).subject
  end

  def test_prompt_none_with_login_required_raises_interaction_required_with_the_return_path
    login = oidc_login(@provider)
    @provider.fail_next(:authorize, "login_required")
    params = redirected_params(login.authorization_url(@session, return_to: "/pedidos", prompt: "none"))

    error = assert_raises(Boto::Oidc::InteractionRequired) { login.complete(@session, params) }

    assert_equal ["login_required", "/pedidos"], [error.code, error.return_to]
    assert_kind_of LOGIN_ERROR, error
  end

  def test_an_access_denied_is_a_plain_provider_error
    login = oidc_login(@provider)
    @provider.fail_next(:authorize, "access_denied")
    params = redirected_params(login.authorization_url(@session))

    error = assert_raises(LOGIN_ERROR) { login.complete(@session, params) }

    refute_kind_of Boto::Oidc::InteractionRequired, error
    assert_equal "access_denied", error.code
  end

  def test_the_identity_carries_the_acr_amr_and_auth_time_of_the_id_token
    login = oidc_login(@provider)
    @provider.next_id_token(acr: "urn:mfa", amr: %w[pwd otp], auth_time: 1_700_000_000)
    identity = log_in(login, @session, @provider)

    assert_equal ["urn:mfa", %w[pwd otp], Time.at(1_700_000_000).utc], [identity.acr, identity.amr, identity.auth_time]
  end

  def test_the_identity_has_no_authentication_context_when_the_id_token_has_none
    @provider.next_id_token(auth_time: nil)
    identity = log_in(oidc_login(@provider), @session, @provider)

    assert_equal [nil, [], nil], [identity.acr, identity.amr, identity.auth_time]
  end

  private

  def nonce_in(url) = Rack::Utils.parse_query(URI(url.to_s).query).fetch("nonce")

  def send_to_provider(url)
    Rack::MockRequest.new(@provider).get(URI(url.to_s).request_uri)
  end

  # The callback's params after the provider answers the redirect (the approval, or the error when it has one).
  def redirected_params(url)
    location = Rack::MockRequest.new(@provider).get(URI(url.to_s).request_uri).headers["location"]
    Rack::Utils.parse_query(URI(location).query)
  end

  def log_in_with(login, **request)
    login.complete(@session, redirected_params(login.authorization_url(@session, **request)))
  end
end
