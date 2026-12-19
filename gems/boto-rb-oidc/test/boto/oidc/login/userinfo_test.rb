# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/login_helpers"

class LoginUserinfoTest < Minitest::Test
  include LoginHelpers

  FAKE = Boto::Oidc::Testing::FakeProvider
  LOGIN_ERROR = Boto::OAuth2::LoginError
  USERINFO_JWT = "application/jwt"
  JWS_ALG = "RS256"

  # Answers with a fixed userinfo JWT, so a test picks the key and the claims that sign it.
  class JwtApp
    def initialize(token)
      @token = token
    end

    def call(_env) = [200, { LoginHelpers::CONTENT_TYPE => USERINFO_JWT }, [@token]]
  end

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

  def test_a_userinfo_body_that_is_not_an_object_is_refused
    http = userinfo_http(JsonApp.new([FAKE::SUBJECT]))

    assert_login_refused(http, "not an object")
  end

  def test_a_signed_userinfo_jwt_is_accepted_and_joined
    @provider.userinfo_as_jwt!(email: "ana@loja.com", name: "Ana")
    identity = log_in(oidc_login(@provider, options: { userinfo: true }, http: userinfo_http(@provider)),
                      @session, @provider)

    assert_equal "ana@loja.com", identity.email
    assert_equal "Ana", identity.name
  end

  def test_a_userinfo_jwt_without_iss_and_aud_is_accepted
    # OIDC Core 5.3.2: iss and aud are checked when present.
    @provider.userinfo_as_jwt!(iss: nil, aud: nil)
    identity = log_in(oidc_login(@provider, options: { userinfo: true }, http: userinfo_http(@provider)),
                      @session, @provider)

    assert_equal FAKE::SUBJECT, identity.subject
  end

  def test_a_userinfo_jwt_for_another_subject_is_refused
    assert_jwt_refused({ sub: "outra" }, "does not match")
  end

  def test_a_userinfo_jwt_with_another_issuer_is_refused
    assert_jwt_refused({ iss: "https://outro.test" }, "iss does not match")
  end

  def test_a_userinfo_jwt_for_another_client_is_refused
    assert_jwt_refused({ aud: "outro-cliente" }, "aud does not contain the client_id")
  end

  def test_a_userinfo_jwt_signed_by_another_key_is_refused
    token = signed_userinfo(key: OpenSSL::PKey::RSA.new(2048))
    error = assert_login_refused(userinfo_http(JwtApp.new(token)), "signature is invalid")

    refute_includes error.message, token
  end

  def test_an_encrypted_userinfo_is_refused
    assert_login_refused(userinfo_http(JwtApp.new(FAKE::COMPACT_JWE)), "encrypted userinfo is not supported")
  end

  private

  def signed_userinfo(claims = {}, key: @provider.signing_key, kid: @provider.signing_kid)
    payload = { "iss" => FAKE::ISSUER, "aud" => ProviderFlow::CLIENT_ID, "sub" => FAKE::SUBJECT }.merge(claims).compact
    JWT.encode(payload, key, JWS_ALG, { "kid" => kid })
  end

  def assert_jwt_refused(claims, reason)
    @provider.userinfo_as_jwt!(**claims)
    assert_login_refused(userinfo_http(@provider), reason)
  end

  def assert_login_refused(http, reason)
    error = assert_raises(LOGIN_ERROR) do
      log_in(oidc_login(@provider, options: { userinfo: true }, http:), @session, @provider)
    end

    assert_includes error.message, reason
    error
  end
end
