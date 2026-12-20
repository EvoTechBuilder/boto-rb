# frozen_string_literal: true

require "test_helper"
require "cgi"
require "json"
require "net/http"
require "rack/mock_request"
require "rack/utils"
require "uri"
require_relative "../support/oidc_app_fixtures"

# The login, the bearer token, the client credentials and the logout against a Keycloak with the realm of
# realm.json. The CI starts it; locally the suite is skipped unless BOTO_TEST_KEYCLOAK_URL points to one. The app's
# calls go through the gems' own HTTP client. The user's browser is simulated with Net::HTTP, which only this test uses.
class KeycloakTest < Minitest::Test
  include OidcAppFixtures

  KEYCLOAK_URL = ENV.fetch("BOTO_TEST_KEYCLOAK_URL", nil)&.chomp("/")
  REALM = "boto-test"
  APP_REDIRECT = "https://app.test/login/corp/callback"
  APP_HOME = "https://app.test/bye"
  ANA = "ana"
  ANA_PASSWORD = "ana-test-password"
  EXIT_PAGE_REFRESH = /<meta http-equiv="refresh" content="0; url=([^"]+)">/

  # The user's browser at Keycloak: it keeps the cookies Keycloak sets and follows the redirects that stay there.
  class Browser
    MAX_REDIRECTS = 10
    FORM_ACTION = /id="kc-form-login"[^>]*action="([^"]+)"/
    LOGOUT_CONFIRM = "logout-confirm"
    LOGOUT_FORM = /action="([^"]*#{LOGOUT_CONFIRM}[^"]*)"/
    SESSION_CODE = /name="session_code" value="([^"]+)"/

    def initialize(keycloak_url)
      @keycloak_url = keycloak_url
      @cookies = {}
    end

    # Opens a URL at Keycloak and returns the first URL the browser is sent to outside it.
    def open(url) = follow(send_request(Net::HTTP::Get, url))

    # Fills the login page reached from authorization_url, as a user does, and returns where the browser goes next.
    def sign_in(authorization_url, username:, password:)
      page = send_request(Net::HTTP::Get, authorization_url)
      action = CGI.unescapeHTML(page.body[FORM_ACTION, 1].to_s)
      follow(send_request(Net::HTTP::Post, action, username:, password:, credentialId: ""))
    end

    private

    def follow(response)
      MAX_REDIRECTS.times do
        response = confirm_logout(response) if response.body.to_s.include?(LOGOUT_CONFIRM)
        location = response["location"] or raise "Keycloak did not redirect (HTTP #{response.code})"
        return location unless location.start_with?(@keycloak_url)

        response = send_request(Net::HTTP::Get, location)
      end
      raise "Keycloak redirected more than #{MAX_REDIRECTS} times"
    end

    # Without an id_token_hint, Keycloak asks before ending an SSO session; the browser answers as the form does.
    def confirm_logout(response)
      action = CGI.unescapeHTML(response.body[LOGOUT_FORM, 1])
      session_code = response.body[SESSION_CODE, 1]
      send_request(Net::HTTP::Post, "#{@keycloak_url}#{action}", session_code:, confirmLogout: "true")
    end

    def send_request(request_class, url, form = nil)
      uri = URI(url)
      request = request_class.new(uri)
      request["Cookie"] = @cookies.map { |name, value| "#{name}=#{value}" }.join("; ") unless @cookies.empty?
      request.set_form_data(form) if form
      response = Net::HTTP.start(uri.host, uri.port) { |http| http.request(request) }
      store_cookies(response)
      response
    end

    def store_cookies(response)
      response.get_fields("set-cookie").to_a.each do |header|
        name, value = header.split(";", 2).first.split("=", 2)
        @cookies[name] = value
      end
    end
  end

  def setup
    skip "set BOTO_TEST_KEYCLOAK_URL to run the Keycloak suite" unless KEYCLOAK_URL

    @browser = Browser.new(KEYCLOAK_URL)
  end

  def test_login_with_pkce_signs_the_user_in
    app = start_oidc_app(providers: { corp: corp_options })

    start = get(app, "/login/corp")

    assert_equal "S256", query_of(start)["code_challenge_method"]
    login = me(app, sign_in_cookie(app, start))
    assert_equal ["corp", "ana@boto.test"], login.values_at("provider", "email")
  end

  # The session keeps no Keycloak tokens here: with them the session cookie passes the 4 KB limit.
  def test_bearer_strategy_accepts_the_audience_of_this_api_only
    token = client_credentials_clients.client(:api).token

    assert_equal "boto-api", bearer_strategy(audience: "boto-api").call(bearer_env(token))[:azp]
    assert_nil bearer_strategy(audience: "other-api").call(bearer_env(token))
  end

  def test_client_credentials_token_is_cached
    clients = client_credentials_clients

    token = clients.client(:api).token

    assert_same token, clients.client(:api).token
  end

  def test_logout_ends_the_keycloak_session_and_goes_back_to_the_app
    app = start_oidc_app(providers: { corp: corp_options })
    cookie = sign_in_cookie(app, get(app, "/login/corp"))

    response = Rack::MockRequest.new(app).post("/logout/corp?#{URI.encode_www_form(return_to: '/bye')}",
                                               "HTTP_COOKIE" => cookie)

    end_session = location_of(response)
    assert end_session.start_with?("#{issuer}/protocol/openid-connect/logout")
    assert_equal APP_HOME, query_of(response)["post_logout_redirect_uri"]
    assert_equal APP_HOME, @browser.open(end_session)
    assert_nil me(app, cookie_of(response))
  end

  # The browser's form submit gets the exit page: its meta refresh is the end_session URL, which form-action does not
  # check, and following it ends the Keycloak session as the redirect does.
  def test_logout_from_an_html_form_goes_to_keycloak_through_the_exit_page
    app = start_oidc_app(providers: { corp: corp_options })
    cookie = sign_in_cookie(app, get(app, "/login/corp"))

    response = Rack::MockRequest.new(app).post("/logout/corp?#{URI.encode_www_form(return_to: '/bye')}",
                                               "HTTP_COOKIE" => cookie, "HTTP_ACCEPT" => "text/html")

    assert_equal 200, response.status
    end_session = CGI.unescapeHTML(response.body[EXIT_PAGE_REFRESH, 1].to_s)
    assert end_session.start_with?("#{issuer}/protocol/openid-connect/logout")
    assert_equal APP_HOME, @browser.open(end_session)
    assert_nil me(app, cookie_of(response))
  end

  # The sign out revokes the refresh_token at Keycloak's revocation_endpoint: Keycloak then refuses it to the refresh.
  def test_sign_out_revokes_the_refresh_token_at_keycloak
    plugin = Boto::Plugins::Oidc.new(env_name: "test", providers: { corp: corp_options.merge(keep_tokens: true) },
                                     log: StringIO.new)
    plugin.start
    session = {}
    oidc = Boto::Oidc::Session.new(plugin:, session:)
    authorization_url = oidc.authorization_url(:corp, return_to: APP_HOME).to_s
    returned = @browser.sign_in(authorization_url, username: ANA, password: ANA_PASSWORD)
    oidc.complete(:corp, **Rack::Utils.parse_query(URI(returned).query).transform_keys(&:to_sym))
    oidc.sign_in
    refresh_token = session.dig("boto.oidc", "tokens", "refresh_token")
    # The same refresh works before the sign out, so the refusal below comes from the revocation.
    assert plugin.slot(:corp).loaded.token_request.refresh(refresh_token:)

    oidc.sign_out(provider: :corp)

    assert_raises(Boto::OAuth2::TokenError) do
      plugin.slot(:corp).loaded.token_request.refresh(refresh_token:)
    end
  end

  # A silent login (prompt=none) with no Keycloak session comes back as login_required: the login raises
  # InteractionRequired with the return path, and the callback sends the user on to the interactive login.
  def test_prompt_none_without_a_keycloak_session_raises_interaction_required
    login = Boto::Plugins::Oidc.new(env_name: "test", providers: { corp: corp_options }, log: StringIO.new)
                               .slot(:corp).login
    session = {}

    returned = @browser.open(login.authorization_url(session, return_to: "/pedidos", prompt: "none").to_s)
    error = assert_raises(Boto::Oidc::InteractionRequired) do
      login.complete(session, Rack::Utils.parse_query(URI(returned).query))
    end

    assert_equal ["login_required", "/pedidos"], [error.code, error.return_to]
  end

  private

  def issuer = "#{KEYCLOAK_URL}/realms/#{REALM}"

  def corp_options
    { issuer:, client_id: "boto-web", client_secret: "boto-web-test-secret", redirect_uri: APP_REDIRECT }
  end

  def client_credentials_clients
    clients = Boto::Plugins::Oauth2Clients.new(env_name: "test", clients: { api: api_client_options })
    clients.start
    clients
  end

  def api_client_options
    { issuer:, client_id: "boto-api", client_secret: "boto-api-test-secret", allow_http: true }
  end

  def bearer_strategy(audience:)
    Boto::Authentication::Oidc.new(issuer:, audience:, allow_http: true).load!
  end

  def bearer_env(token) = Rack::MockRequest.env_for("/", "HTTP_AUTHORIZATION" => "Bearer #{token}")

  # The browser's part of a login: the start redirects to Keycloak, the user signs in there, and the callback gets
  # the params Keycloak sent back. Returns the session cookie the callback leaves.
  def sign_in_cookie(app, start)
    returned = @browser.sign_in(location_of(start), username: ANA, password: ANA_PASSWORD)
    params = Rack::Utils.parse_query(URI(returned).query)
    cookie_of(get(app, "/login/corp/callback?#{URI.encode_www_form(params)}", cookie: cookie_of(start)))
  end

  # An endpoint that returns nil answers an empty body, which is how a request without a login reads.
  def me(app, cookie)
    body = get(app, "/me", cookie:).body
    JSON.parse(body) unless body.empty?
  end

  def location_of(response) = response.headers["location"]

  def query_of(response) = Rack::Utils.parse_query(URI(location_of(response)).query)

  def get(app, path, cookie: nil)
    Rack::MockRequest.new(app).get(path, cookie ? { "HTTP_COOKIE" => cookie } : {})
  end
end
