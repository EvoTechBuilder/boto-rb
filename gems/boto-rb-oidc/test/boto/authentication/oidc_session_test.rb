# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock_request"
require "rack/utils"
require "stringio"
require "uri"
require_relative "../../support/oidc_app_fixtures"
require_relative "../../support/resource_server_fixtures"

# The endpoints of a browser's login: the start and the callback skip :auth, the page reads the principal.
module SessionShop
  class Start < Boto::Endpoint
    get "/login/:provider"
    skip :auth
    param :provider, String
    param :return_to, String, required: false
    redirects

    def call(provider:, return_to: nil) = redirect_to oidc.authorization_url(provider, return_to:)
  end

  class Callback < Boto::Endpoint
    get "/login/:provider/callback"
    skip :auth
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

  class Me < Boto::Endpoint
    get "/me"

    def call
      who = principal[:subject] || principal[:sub]
      { frozen: principal.frozen?, symbol_keys: principal.keys.all?(Symbol), who:, tokens: principal.key?(:tokens) }
    end
  end
end

# :auth with the :oidc strategy and login_path: in a real App, next to the :sessions and :oidc plugins.
class Boto::Authentication::OidcSessionTest < Minitest::Test
  include OidcAppFixtures
  include ResourceServerFixtures

  LOGIN_PATH = "/login/corp"
  PROVIDER_KEY = :corp

  def setup
    @provider = oidc_provider
    @http = routed_http
  end

  def test_a_browser_without_a_login_is_sent_to_login_with_the_page_as_return_to
    response = get(build_app, "/me?tab=orders", "HTTP_ACCEPT" => "text/html")

    assert_equal 303, response.status
    assert_equal LOGIN_PATH, URI(location_of(response)).path
    assert_equal "/me?tab=orders", query_of(response)["return_to"]
  end

  def test_return_to_is_escaped_and_the_location_stays_on_the_login_path
    response = get(build_app, "/me?next=//evil.test", "HTTP_ACCEPT" => "text/html")

    assert_nil URI(location_of(response)).host
    assert_equal "/me?next=//evil.test", query_of(response)["return_to"]
  end

  def test_the_redirect_carries_the_script_name_of_a_gateway_mount
    response = get(build_app, "/me", "HTTP_ACCEPT" => "text/html", "SCRIPT_NAME" => "/painel")

    assert_equal "/painel#{LOGIN_PATH}", URI(location_of(response)).path
    assert_equal "/me", query_of(response)["return_to"]
  end

  def test_a_request_that_is_not_html_gets_401_with_the_login_path_in_x_boto_login
    response = get(build_app, "/me", "HTTP_ACCEPT" => "application/json")

    assert_equal 401, response.status
    assert_equal LOGIN_PATH, response.headers["x-boto-login"]
    assert_nil response.headers["location"]
  end

  def test_a_request_preferring_json_to_html_is_not_redirected
    response = get(build_app, "/me", "HTTP_ACCEPT" => "application/json, text/html;q=0.5")

    assert_equal 401, response.status
  end

  def test_the_login_principal_is_a_frozen_hash_with_symbol_keys_and_no_provider_tokens
    app = build_app
    cookie = log_in_cookie(app)
    body = JSON.parse(get(app, "/me", "HTTP_COOKIE" => cookie).body)

    assert_equal({ "frozen" => true, "symbol_keys" => true, "who" => Boto::Oidc::Testing::FakeProvider::SUBJECT,
                   "tokens" => false }, body)
  end

  def test_a_session_wins_over_a_bearer_token_and_a_bearer_token_works_without_one
    app = build_app(issuer: ISSUER, audience: AUDIENCE, jwks_uri: JWKS_URL, http: @http)
    cookie = log_in_cookie(app)
    token = sign(access_claims(sub: "bruno"))
    bearer = { "HTTP_AUTHORIZATION" => "Bearer #{token}" }

    assert_equal "ana", JSON.parse(get(app, "/me", "HTTP_COOKIE" => cookie, **bearer).body)["who"]
    assert_equal "bruno", JSON.parse(get(app, "/me", **bearer).body)["who"]
  end

  def test_without_a_session_the_401_carries_the_bearer_challenge_too
    app = build_app(issuer: ISSUER, audience: AUDIENCE, jwks_uri: JWKS_URL, http: @http)
    response = get(app, "/me", "HTTP_ACCEPT" => "application/json")

    assert_equal LOGIN_PATH, response.headers["x-boto-login"]
    assert_match(/\ABearer/, response.headers["www-authenticate"])
  end

  def test_the_strategy_needs_an_issuer_or_a_login_path
    error = assert_raises(ArgumentError) { Boto::Authentication::Oidc.new(audience: ResourceServerFixtures::AUDIENCE) }

    assert_match(/login_path:/, error.message)
  end

  def test_login_path_needs_the_oidc_plugin
    error = assert_raises(ArgumentError) { build_app(oidc: false) }

    assert_match(/plugin.use :oidc/, error.message)
  end

  def test_login_path_to_another_site_stops_the_boot
    ["https://evil.test/login", "//evil.test/login", "/login/corp?x=1"].each do |path|
      error = assert_raises(ArgumentError) { build_app(login_path: path) }

      assert_match(/must be a path of this site/, error.message)
    end
  end

  def test_login_path_that_is_a_route_without_skip_auth_stops_the_boot
    error = assert_raises(ArgumentError) { build_app(login_path: "/me") }

    assert_match(/GET route of an endpoint with skip :auth/, error.message)
  end

  def test_login_path_that_is_no_route_stops_the_boot
    assert_raises(ArgumentError) { build_app(login_path: "/nowhere") }
  end

  private

  # The app of the tests: the login through the FakeProvider, and the strategy of :auth with the login_path.
  def build_app(oidc: true, **strategy)
    routes = { OIDC_HOST => @provider }
    declared = plugins(oidc:, routes:, strategy: { login_path: LOGIN_PATH, **strategy })
    context = Boto::ProjectContext.new(name: SessionShop.name, env_name: "test", env: {}, plugins: declared)
    SessionShop.extend(Boto::ProjectApp::Namespace).bind_app(context)
    app = Boto::App.new(namespace: SessionShop, env_name: "test", error_output: StringIO.new, plugins: declared)
    app.start
    app
  end

  def plugins(oidc:, routes:, strategy:)
    sessions = Boto::Plugins::Sessions.new(env_name: "test", env: SECRET_ENV)
    auth = Boto::Plugins::Auth.new(env_name: "test", strategy: :oidc, **strategy)
    return [sessions, auth] unless oidc

    [sessions, oidc_plugin(routes), auth]
  end

  def oidc_plugin(routes)
    Boto::Plugins::Oidc.new(env_name: "test", providers: { PROVIDER_KEY => oidc_options(keep_tokens: true) },
                            log: StringIO.new, client_factory: client_factory(routes))
  end

  # The browser's part of a login, as oidc_app_test does it: the start, the provider's approval, the callback.
  def log_in_cookie(app)
    start = get(app, LOGIN_PATH)
    approved = Rack::MockRequest.new(@provider).get(URI(start.headers["location"]).request_uri)
    params = Rack::Utils.parse_query(URI(approved.headers["location"]).query)
    callback = get(app, "#{LOGIN_PATH}/callback?#{URI.encode_www_form(params)}", "HTTP_COOKIE" => cookie_of(start))
    cookie_of(callback)
  end

  def get(app, path, env = {})
    Rack::MockRequest.new(app).get(path, env)
  end

  def location_of(response) = response.headers["location"]

  def query_of(response) = Rack::Utils.parse_query(URI(location_of(response)).query)
end
