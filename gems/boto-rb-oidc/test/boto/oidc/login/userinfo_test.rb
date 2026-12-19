# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/login_helpers"

class LoginUserinfoTest < Minitest::Test
  include LoginHelpers

  FAKE = Boto::Oidc::Testing::FakeProvider
  LOGIN_ERROR = Boto::OAuth2::LoginError

  def setup
    @provider = ProviderFlow.new_provider
    @session = {}
  end

  def test_userinfo_claims_join_the_id_token_claims
    http = userinfo_http(JsonApp.new({ "sub" => FAKE::SUBJECT, "email" => "ana@loja.com", "name" => "Ana" }))
    identity = log_in(oidc_login(@provider, options: { userinfo: true }, http:), @session, @provider)

    assert_equal "ana@loja.com", identity.email
    assert_equal "Ana", identity.name
    assert_equal "ana@loja.com", identity.claims["email"]
  end

  def test_the_userinfo_request_carries_the_access_token
    # The fake userinfo answers only a Bearer token, so the login completes only if the token is sent.
    http = userinfo_http(@provider)
    identity = log_in(oidc_login(@provider, options: { userinfo: true }, http:), @session, @provider)

    assert_equal FAKE::SUBJECT, identity.subject
  end

  def test_a_userinfo_for_another_subject_is_refused
    http = userinfo_http(JsonApp.new({ "sub" => "outra", "email" => "outra@loja.com" }))
    error = assert_raises(LOGIN_ERROR) do
      log_in(oidc_login(@provider, options: { userinfo: true }, http:), @session, @provider)
    end

    assert_includes error.message, "does not match"
    refute_includes error.message, "outra@loja.com"
  end

  def test_a_userinfo_error_status_is_refused_without_the_body
    http = userinfo_http(JsonApp.new({ "sub" => FAKE::SUBJECT, "error" => "secret-body" }, 500))
    error = assert_raises(LOGIN_ERROR) do
      log_in(oidc_login(@provider, options: { userinfo: true }, http:), @session, @provider)
    end

    assert_includes error.message, "status 500"
    refute_includes error.message, "secret-body"
  end
end
