# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/login_helpers"

class LoginProfileFlowTest < Minitest::Test
  include LoginHelpers

  SERVER = Boto::OAuth2::Testing::FakeServer
  LOGIN_ERROR = Boto::OAuth2::LoginError
  REDIRECT_URI = ProviderFlow::REDIRECT_URI

  class GithubProfile < Boto::OAuth2::Profile
    issuer "https://github.com"
    hosts "api.github.com"

    def call(token)
      user = get("https://api.github.com/user", token)
      { subject: user["id"], name: user["name"], email: user["email"], email_verified: true, claims: user }
    end
  end

  def setup
    @server = build_server(serve_user: true)
    @session = {}
  end

  def test_the_identity_comes_from_the_profile_with_no_nonce_and_no_id_token
    login = github_login(@server)
    identity = log_in(login, @session, @server, return_to: "/pedidos")

    assert_equal "github", identity.provider
    assert_equal "https://github.com", identity.issuer
    assert_equal "42", identity.subject
    assert_equal "Ana", identity.name
    assert_equal "ana@loja.com", identity.email
    assert_equal "/pedidos", identity.return_to
    assert_equal 42, identity.claims["id"]
  end

  def test_the_redirect_has_no_nonce
    login = github_login(@server)
    refute_includes login.authorization_url(@session).to_s, "nonce"
    assert_empty @session["boto.oauth2"]["extra_state"]
  end

  def test_the_request_parameters_reach_the_oauth2_provider
    login = github_login(@server)
    url = login.authorization_url(@session, prompt: "select_account", login_hint: "ana@loja.com").to_s
    Rack::MockRequest.new(@server).get(URI(url).request_uri)

    assert_equal ["select_account", "ana@loja.com"],
                 @server.last_authorization_params.values_at("prompt", "login_hint")
  end

  def test_keep_tokens_keeps_the_access_token_and_no_id_token
    identity = log_in(github_login(@server, keep_tokens: true), @session, @server)

    refute_nil identity.tokens[:access_token]
    assert_nil identity.tokens[:id_token]
  end

  def test_a_profile_that_cannot_read_the_user_is_a_login_error_without_the_body
    server = build_server(serve_user: false)
    error = assert_raises(LOGIN_ERROR) { log_in(github_login(server), @session, server) }

    assert_includes error.message, "status 404"
  end

  private

  def build_server(serve_user:)
    server = SERVER.new(client_id: ProviderFlow::CLIENT_ID, client_secret: ProviderFlow::CLIENT_SECRET,
                        redirect_uri: REDIRECT_URI)
    server.serve_api("/user", { "id" => 42, "name" => "Ana", "email" => "ana@loja.com" }) if serve_user
    server
  end

  # The oauth2: Loaded, built by hand over the FakeServer's transport, since load! reaches the network.
  def github_login(server, keep_tokens: false)
    transport = server.transport
    token_request = Boto::OAuth2::TokenRequest.new(client_id: ProviderFlow::CLIENT_ID,
                                                   client_secret: ProviderFlow::CLIENT_SECRET,
                                                   token_url: SERVER::TOKEN_URL, http: transport)
    authorization = Boto::OAuth2::Authorization.new(provider: "github", authorize_url: SERVER::AUTHORIZE_URL,
                                                    client_id: ProviderFlow::CLIENT_ID, redirect_uri: REDIRECT_URI,
                                                    token_request:)
    loaded = Boto::OAuth2::ProviderConfig::Loaded.new(authorization:, token_request:,
                                                      profile: GithubProfile.new(http: transport))
    Boto::Oidc::Login.new(provider: "github", loaded:, options: { keep_tokens: })
  end
end
