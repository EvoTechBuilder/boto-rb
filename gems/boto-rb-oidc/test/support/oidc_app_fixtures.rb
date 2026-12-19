# frozen_string_literal: true

require "rack/mock_request"
require "rack/utils"
require "stringio"
require "uri"
require_relative "login_helpers"

# The :oidc plugin inside a real App: an OpenID provider (FakeProvider, on provider.test) and an OAuth 2.0 provider
# (FakeServer, on github.test), both in Rack. The client factory routes each call by its host, so nothing reaches
# the network. The endpoints are the ones a project writes: start, callback, logout, and two reads of the session.
module OidcAppFixtures
  OIDC_NAME = :corp
  OAUTH2_NAME = :github
  OIDC_CLIENT_ID = "app-oidc"
  OIDC_CLIENT_SECRET = "oidc-secret"
  OAUTH2_CLIENT_ID = "app-gh"
  OAUTH2_CLIENT_SECRET = "gh-secret"
  OIDC_REDIRECT = "https://app.test/login/corp/callback"
  OAUTH2_REDIRECT = "https://app.test/login/github/callback"
  OIDC_HOST = URI(Boto::Oidc::Testing::FakeProvider::ISSUER).host
  OAUTH2_HOST = "github.test"
  OAUTH2_SUBJECT = "octocat"
  SECRET_ENV = { "BOTO_SECRET_KEY" => "s" * 32 }.freeze
  Clock = Struct.new(:now)
  Switch = Struct.new(:down)

  # The subject of a GitHub-like API: the login of the token's owner.
  class GithubProfile < Boto::OAuth2::Profile
    issuer "https://github.test"
    hosts OAUTH2_HOST

    def call(token) = { subject: get("https://#{OAUTH2_HOST}/api/me", token).fetch("login") }
  end

  module_function

  def oidc_provider
    Boto::Oidc::Testing::FakeProvider.new(client_id: OIDC_CLIENT_ID, client_secret: OIDC_CLIENT_SECRET,
                                          redirect_uri: OIDC_REDIRECT)
  end

  def oauth2_server
    server = Boto::OAuth2::Testing::FakeServer.new(client_id: OAUTH2_CLIENT_ID, client_secret: OAUTH2_CLIENT_SECRET,
                                                   redirect_uri: OAUTH2_REDIRECT)
    server.serve_api("/api/me", { "login" => OAUTH2_SUBJECT })
    server
  end

  def oidc_options(**changes)
    { issuer: Boto::Oidc::Testing::FakeProvider::ISSUER, client_id: OIDC_CLIENT_ID,
      client_secret: OIDC_CLIENT_SECRET, redirect_uri: OIDC_REDIRECT }.merge(changes)
  end

  # Discovery off with the endpoints listed by hand: the provider announces no end_session_endpoint.
  def oidc_options_without_end_session
    issuer = Boto::Oidc::Testing::FakeProvider::ISSUER
    path = Boto::Oidc::Testing::FakeProvider
    oidc_options(discovery: false, authorization_endpoint: "#{issuer}#{path::AUTHORIZE_PATH}",
                 token_endpoint: "#{issuer}#{path::TOKEN_PATH}", jwks_uri: "#{issuer}#{path::JWKS_PATH}")
  end

  def oauth2_options
    { client_id: OAUTH2_CLIENT_ID, client_secret: OAUTH2_CLIENT_SECRET, redirect_uri: OAUTH2_REDIRECT,
      oauth2: { authorize_url: "https://#{OAUTH2_HOST}/authorize", token_url: "https://#{OAUTH2_HOST}/token",
                profile: GithubProfile } }
  end

  # Routes each call to its provider by host. The switch makes every call fail while it is down.
  def client_factory(providers, switch: Switch.new(false))
    lambda do |uri|
      raise Boto::OAuth2::Error, "provider is down" if switch.down

      LoginHelpers::FormClient.new(providers.fetch(uri.host))
    end
  end

  # Builds the plugin with these options, binds the namespace as the boot does, and starts an App over it.
  def start_oidc_app(providers: {}, namespace: OidcLogin, plugin: {}, sessions: true, log: StringIO.new)
    oidc = Boto::Plugins::Oidc.new(env_name: "test", providers:, log:, **plugin)
    declared = sessions ? [Boto::Plugins::Sessions.new(env_name: "test", env: SECRET_ENV), oidc] : [oidc]
    context = Boto::ProjectContext.new(name: namespace.name, env_name: "test", env: {}, plugins: declared)
    namespace.extend(Boto::ProjectApp::Namespace).bind_app(context)
    app = Boto::App.new(namespace:, env_name: "test", error_output: StringIO.new, plugins: declared)
    app.start
    app
  end

  def cookie_of(response) = response.headers["set-cookie"].to_s.split(";", 2).first
end

# The endpoints of the login tests: what a project writes with `oidc`.
module OidcLogin
  class Start < Boto::Endpoint
    get "/login/:provider"
    param :provider, String
    param :return_to, String, required: false
    redirects

    def call(provider:, return_to: nil) = redirect_to oidc.authorization_url(provider, return_to:)
  end

  class Callback < Boto::Endpoint
    get "/login/:provider/callback"
    param :provider, String
    param :code, String
    param :state, String
    param :iss, String, required: false
    redirects

    def call(provider:, code:, state:, iss: nil)
      identity = oidc.complete(provider, code:, state:, iss:)
      oidc.sign_in(subject: identity.subject, email: identity.email)
      redirect_to identity.return_to
    end
  end

  class Logout < Boto::Endpoint
    post "/logout"
    param :return_to, String, required: false
    redirects

    def call(return_to: nil) = redirect_to oidc.sign_out(return_to:)
  end

  class ProviderLogout < Boto::Endpoint
    post "/logout/:provider"
    param :provider, String
    param :return_to, String, required: false
    redirects

    def call(provider:, return_to: nil) = redirect_to oidc.sign_out(provider:, return_to:)
  end

  class Refresh < Boto::Endpoint
    get "/refresh/:provider"
    param :provider, String

    def call(provider:) = { renewed: !oidc.refresh(provider).access_token.nil? }
  end

  class Me < Boto::Endpoint
    get "/me"

    def call = env[Boto::Plugins::Sessions::SESSION_ENV]["boto.oidc"]
  end
end
