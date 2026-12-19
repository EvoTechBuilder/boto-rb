# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require_relative "../../support/resource_server_fixtures"

# :auth with an :oidc named strategy (staff) inside a real Boto::App, next to the project's own :jwt default.
module OidcShop
  SECRET = "default-secret-of-the-test-0123456789"
  REQUESTS = 10

  class Staff < Boto::Endpoint
    get "/staff"
    authenticate :staff

    def call = { sub: principal[:sub] }
  end
end

class Boto::Authentication::OidcAppTest < Minitest::Test
  include ResourceServerFixtures

  def setup
    @http = routed_http
    @app = build_app
    @mock = Rack::MockRequest.new(@app)
  end

  def test_staff_token_reaches_the_endpoint
    response = get("/staff", bearer: sign(access_claims))

    assert_equal 200, response.status
    assert_equal "ana", JSON.parse(response.body)["sub"]
  end

  def test_token_of_another_api_answers_401_with_the_bearer_challenge
    response = get("/staff", bearer: sign(access_claims(aud: "billing-api")))

    assert_equal 401, response.status
    assert_match(/\ABearer/, response.headers["www-authenticate"])
  end

  def test_default_jwt_token_does_not_pass_the_staff_strategy
    token = JWT.encode(access_claims, OidcShop::SECRET, "HS256")

    assert_equal 401, get("/staff", bearer: token).status
  end

  def test_requests_make_no_http_after_start
    calls = @http.calls.size

    OidcShop::REQUESTS.times { assert_equal 200, get("/staff", bearer: sign(access_claims)).status }

    assert_equal calls, @http.calls.size
  end

  def test_openapi_lists_the_openid_connect_scheme_of_the_staff_strategy
    document = Boto::OpenAPI.generate(@app, title: "orders", version: "1")
    schemes = document.dig("components", "securitySchemes")

    assert_equal({ "type" => "openIdConnect", "openIdConnectUrl" => DISCOVERY_URL }, schemes.values.first)
  end

  private

  def build_app
    config = Boto::Configuration.new(env_name: "production")
                                .declare_plugin(:auth, strategy: :jwt, algorithms: ["HS256"], secret: OidcShop::SECRET,
                                                       strategies: { staff: oidc_definition })
    app = Boto::App.new(namespace: OidcShop, plugins: config.plugins, env_name: "production",
                        error_output: StringIO.new)
    app.start
    app
  end

  def oidc_definition
    { strategy: :oidc, issuer: ISSUER, audience: AUDIENCE, jwks_uri: JWKS_URL, http: @http }
  end

  def get(path, bearer:)
    @mock.get(path, "HTTP_AUTHORIZATION" => "Bearer #{bearer}")
  end
end
