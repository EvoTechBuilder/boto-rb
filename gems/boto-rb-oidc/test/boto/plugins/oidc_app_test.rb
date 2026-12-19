# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock_request"
require "rack/utils"
require "uri"
require_relative "../../support/oidc_app_fixtures"

# The :oidc plugin in a real App, with endpoints written with `oidc`: logins through both providers, the logout, the
# refresh, and a provider that is down at boot.
class OidcAppTest < Minitest::Test
  include OidcAppFixtures

  def setup
    @switch = Switch.new(false)
    @clock = Clock.new(Time.at(0))
    @oidc_provider = oidc_provider
    @oauth2_server = oauth2_server
  end

  def test_both_providers_log_in_through_the_endpoints
    app = start_app(providers: { corp: oidc_options, github: oauth2_options })

    corp = me(app, log_in_cookie(app, "/login/corp", @oidc_provider))
    github = me(app, log_in_cookie(app, "/login/github", @oauth2_server))

    assert_equal %w[corp ana], corp.values_at("provider", "subject")
    assert_equal ["github", OAUTH2_SUBJECT], github.values_at("provider", "subject")
  end

  def test_the_login_is_kept_under_the_session_key_boto_oidc
    app = start_app(providers: { corp: oidc_options })

    login = me(app, log_in_cookie(app, "/login/corp", @oidc_provider))

    assert_equal "corp", login["provider"]
  end

  def test_an_unknown_provider_is_not_found
    app = start_app(providers: { corp: oidc_options })

    assert_equal 404, get(app, "/login/nope").status
  end

  def test_logout_clears_the_login_and_goes_to_the_return_path
    app = start_app(providers: { corp: oidc_options })
    cookie = log_in_cookie(app, "/login/corp", @oidc_provider)

    response = post(app, "/logout", cookie:, return_to: "/bye")

    assert_equal "/bye", response.headers["location"]
    assert_nil me(app, cookie_of(response))
  end

  def test_logout_with_a_return_path_that_leaves_the_site_goes_to_the_default
    app = start_app(providers: { corp: oidc_options }, plugin: { return_to_default: "/home" })
    cookie = log_in_cookie(app, "/login/corp", @oidc_provider)

    response = post(app, "/logout", cookie:, return_to: "//evil.test")

    assert_equal "/home", response.headers["location"]
  end

  def test_logout_at_the_provider_goes_to_its_end_session_with_the_id_token_hint
    app = start_app(providers: { corp: oidc_options(keep_tokens: true) })
    cookie = log_in_cookie(app, "/login/corp", @oidc_provider)
    id_token = me(app, cookie).dig("tokens", "id_token")

    response = post(app, "/logout/corp", cookie:, return_to: "/bye")

    assert location_of(response).start_with?("#{Boto::Oidc::Testing::FakeProvider::ISSUER}/logout?")
    assert_equal({ "client_id" => OIDC_CLIENT_ID, "post_logout_redirect_uri" => "https://app.test/bye",
                   "id_token_hint" => id_token }, query_of(response))
    assert_nil me(app, cookie_of(response))
  end

  def test_logout_at_the_provider_leaves_out_the_id_token_hint_when_it_was_not_kept
    app = start_app(providers: { corp: oidc_options })
    cookie = log_in_cookie(app, "/login/corp", @oidc_provider)

    response = post(app, "/logout/corp", cookie:, return_to: "/bye")

    assert_equal %w[client_id post_logout_redirect_uri], query_of(response).keys
  end

  def test_logout_at_the_provider_uses_the_post_logout_redirect_uri_option
    app = start_app(providers: { corp: oidc_options(post_logout_redirect_uri: "https://app.test/goodbye") })
    cookie = log_in_cookie(app, "/login/corp", @oidc_provider)

    response = post(app, "/logout/corp", cookie:, return_to: "/bye")

    assert_equal "https://app.test/goodbye", query_of(response)["post_logout_redirect_uri"]
  end

  def test_logout_at_the_provider_with_a_return_path_that_leaves_the_site_goes_to_the_default
    app = start_app(providers: { corp: oidc_options })
    cookie = log_in_cookie(app, "/login/corp", @oidc_provider)

    response = post(app, "/logout/corp", cookie:, return_to: "//evil.test")

    assert_equal "https://app.test/", query_of(response)["post_logout_redirect_uri"]
  end

  def test_a_provider_without_end_session_endpoint_only_clears_the_session
    app = start_app(providers: { corp: oidc_options_without_end_session })
    cookie = log_in_cookie(app, "/login/corp", @oidc_provider)

    response = post(app, "/logout/corp", cookie:, return_to: "/bye")

    assert_equal "/bye", response.headers["location"]
    assert_nil me(app, cookie_of(response))
  end

  def test_an_oauth2_provider_only_clears_the_session
    app = start_app(providers: { github: oauth2_options })
    cookie = log_in_cookie(app, "/login/github", @oauth2_server)

    response = post(app, "/logout/github", cookie:, return_to: "/bye")

    assert_equal "/bye", response.headers["location"]
    assert_nil me(app, cookie_of(response))
  end

  def test_refresh_renews_the_access_token_kept_in_the_session
    app = start_app(providers: { corp: oidc_options(keep_tokens: true) })
    cookie = log_in_cookie(app, "/login/corp", @oidc_provider)
    before = me(app, cookie).fetch("tokens")

    response = get(app, "/refresh/corp", cookie:)
    after = me(app, cookie_of(response)).fetch("tokens")

    assert_equal({ "renewed" => true }, JSON.parse(response.body))
    refute_equal before["access_token"], after["access_token"]
    assert_kind_of Integer, after["expires_at"]
  end

  def test_refresh_replaces_the_kept_id_token_with_the_one_the_refresh_answers
    app = start_app(providers: { corp: oidc_options(keep_tokens: true) })
    cookie = log_in_cookie(app, "/login/corp", @oidc_provider)
    before = me(app, cookie).fetch("tokens")
    @oidc_provider.next_id_token(**refreshed_claims(before["id_token"]))

    response = get(app, "/refresh/corp", cookie:)
    after = me(app, cookie_of(response)).fetch("tokens")

    assert_equal({ "renewed" => true }, JSON.parse(response.body))
    refute_equal before["id_token"], after["id_token"]
  end

  def test_refresh_with_another_subject_keeps_the_session_as_it_was
    app = start_app(providers: { corp: oidc_options(keep_tokens: true) })
    cookie = log_in_cookie(app, "/login/corp", @oidc_provider)
    before = me(app, cookie)
    @oidc_provider.next_id_token(**refreshed_claims(before["tokens"]["id_token"]), sub: "bia")

    response = get(app, "/refresh/corp", cookie:)

    refute_equal 200, response.status
    assert_equal before, me(app, cookie)
  end

  def test_a_provider_down_at_boot_answers_503_until_it_is_back
    @switch.down = true
    app = start_app(providers: { corp: oidc_options })

    assert_equal 503, get(app, "/login/corp").status

    @switch.down = false
    @clock.now = Time.at(31)

    response = get(app, "/login/corp")

    refute_equal 503, response.status
    assert_match(%r{\Ahttps://provider\.test/authorize}, response.headers["location"])
  end

  def test_the_health_check_is_503_while_a_provider_is_down
    @switch.down = true
    app = start_app(providers: { corp: oidc_options })

    refute oidc_health(app)

    @switch.down = false
    @clock.now = Time.at(31)

    assert oidc_health(app)
  end

  def test_the_boot_stops_without_the_sessions_plugin
    error = assert_raises(ArgumentError) { start_app(providers: { corp: oidc_options }, sessions: false) }

    assert_match(/plugin.use :sessions/, error.message)
  end

  private

  def start_app(providers:, plugin: {}, sessions: true)
    routes = { OIDC_HOST => @oidc_provider, OAUTH2_HOST => @oauth2_server }
    start_oidc_app(providers:, sessions:,
                   plugin: { client_factory: client_factory(routes, switch: @switch), clock: @clock, **plugin })
  end

  def oidc_health(app)
    app.plugins.find { |plugin| plugin.class.plugin_name == :oidc }.health_checks[:oidc].call
  end

  # An endpoint that returns nil answers an empty body, which is how a request without a login reads.
  def me(app, cookie)
    body = get(app, "/me", cookie:).body
    JSON.parse(body) unless body.empty?
  end

  # The claims a refresh keeps from the login's id_token (auth_time), with a new iat and exp, so the token differs.
  def refreshed_claims(id_token)
    claims = JWT.decode(id_token, nil, false).first

    { auth_time: claims["auth_time"], iat: claims["iat"] + 1, exp: claims["exp"] + 1 }
  end

  # The browser's part of a login: the start redirects to the provider, the provider approves, and the callback gets
  # the params the provider sent back. Returns the session cookie the callback leaves.
  def log_in_cookie(app, path, provider)
    start = get(app, path)
    approved = Rack::MockRequest.new(provider).get(URI(start.headers["location"]).request_uri)
    params = Rack::Utils.parse_query(URI(approved.headers["location"]).query)
    callback = get(app, "#{path}/callback?#{URI.encode_www_form(params)}", cookie: cookie_of(start))
    cookie_of(callback)
  end

  def location_of(response) = response.headers["location"]

  def query_of(response) = Rack::Utils.parse_query(URI(location_of(response)).query)

  def get(app, path, cookie: nil)
    Rack::MockRequest.new(app).get(path, cookie ? { "HTTP_COOKIE" => cookie } : {})
  end

  def post(app, path, cookie:, return_to:)
    Rack::MockRequest.new(app).post("#{path}?#{URI.encode_www_form(return_to:)}", "HTTP_COOKIE" => cookie)
  end
end
