# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"

# Named strategies (proposal 0063): the project's :auth declares :admin (a JWT) in config/plugins.rb, and the
# endpoints borrow it with authenticate :admin. Each boot-error case has its own namespace, so it stays out of the shop.
module NamedStrategiesShop
  ADMIN_SECRET = "admin-secret-of-the-test-0123456789"
  OTHER_SECRET = "another-secret-of-the-test-0123456789"
  PARTNER_TOKEN = "partner-token"
  ALGORITHM = "HS256"
  TOKEN_TTL = 60
  EXPIRED_BY = 3600
  STRATEGIES = { admin: { strategy: :jwt, algorithms: [ALGORITHM], secret: ADMIN_SECRET } }.freeze
  PastClock = Struct.new(:now)

  class Slots < Boto::Endpoint
    get "/slots"

    def call = { slots: [] }
  end

  class Partners < Boto::Endpoint
    get "/admin/partners"
    authenticate :admin

    def call = { partners: [] }
  end

  class DeletePartner < Boto::Endpoint
    delete "/admin/partners/:id"
    authenticate :admin
    param :id, Integer

    def call(id:) = { id: id, deleted: true }
  end

  class Ping < Boto::Endpoint
    get "/ping"
    skip :auth

    def call = { status: "up" }
  end
end

module NamedStrategiesUnknown
  class Partners < Boto::Endpoint
    get "/partners"
    authenticate :nope

    def call = {}
  end
end

module NamedStrategiesOptions
  class Partners < Boto::Endpoint
    get "/partners"
    authenticate :admin, header: "X"

    def call = {}
  end
end

class NamedStrategiesTest < Minitest::Test
  def setup
    @app = build_app(NamedStrategiesShop)
    @mock = Rack::MockRequest.new(@app)
  end

  def test_admin_token_opens_admin_endpoint
    assert_equal 200, get("/admin/partners", token: admin_token).status
  end

  def test_partner_token_is_refused_on_admin_endpoint
    assert_equal 401, get("/admin/partners", token: NamedStrategiesShop::PARTNER_TOKEN).status
  end

  def test_missing_token_is_refused_on_admin_endpoint
    assert_equal 401, get("/admin/partners").status
  end

  def test_expired_admin_token_is_refused
    assert_equal 401, get("/admin/partners", token: expired_admin_token).status
  end

  def test_admin_token_signed_with_another_secret_is_refused
    assert_equal 401, get("/admin/partners", token: foreign_token).status
  end

  def test_admin_token_opens_admin_delete
    assert_equal 200, request("DELETE", "/admin/partners/7", token: admin_token).status
  end

  def test_partner_token_opens_common_endpoint
    assert_equal 200, get("/slots", token: NamedStrategiesShop::PARTNER_TOKEN).status
  end

  def test_admin_token_is_refused_on_common_endpoint
    assert_equal 401, get("/slots", token: admin_token).status
  end

  def test_skipped_endpoint_needs_no_token
    assert_equal 200, get("/ping").status
  end

  def test_admin_endpoints_share_the_strategy_instance
    partners = @app.auth_for(NamedStrategiesShop::Partners)
    delete = @app.auth_for(NamedStrategiesShop::DeletePartner)

    assert_same partners.strategy, delete.strategy
    assert_equal "admin", partners.scheme_name
  end

  def test_openapi_documents_the_named_strategy_under_its_name
    document = Boto::OpenAPI.generate(@app, title: "shop", version: "1")

    assert_equal "JWT", document.dig("components", "securitySchemes", "admin", "bearerFormat")
    assert_equal "bearer", document.dig("components", "securitySchemes", "bearer", "scheme")
    assert_equal [{ "admin" => [] }], document.dig("paths", "/admin/partners", "get", "security")
    assert_equal [{ "bearer" => [] }], document.dig("paths", "/slots", "get", "security")
  end

  def test_boot_refuses_an_unknown_strategy_name
    error = assert_raises(Boto::App::BootError) { build_app(NamedStrategiesUnknown) }

    assert_includes error.message, "unknown auth strategy :nope"
  end

  def test_boot_refuses_options_on_a_named_strategy
    error = assert_raises(Boto::App::BootError) { build_app(NamedStrategiesOptions) }

    assert_includes error.message, "authenticate :admin uses a strategy of config/plugins.rb; its options go there"
  end

  private

  def build_app(namespace)
    configuration = Boto::Configuration.new(env_name: "production")
                                       .declare_plugin(:auth, strategy: :bearer, tokens: [NamedStrategiesShop::PARTNER_TOKEN],
                                                              strategies: NamedStrategiesShop::STRATEGIES)
    @configuration = configuration
    Boto::App.new(namespace: namespace, plugins: configuration.plugins, env_name: "production",
                  error_output: StringIO.new)
  end

  def admin_token
    @configuration.plugin(:auth).issue_token({ sub: "root" }, expires_in: NamedStrategiesShop::TOKEN_TTL,
                                                              strategy: :admin)
  end

  def expired_admin_token
    clock = NamedStrategiesShop::PastClock.new(Time.now - NamedStrategiesShop::EXPIRED_BY)
    Boto::Security::Token.issue({ sub: "root" }, expires_in: NamedStrategiesShop::TOKEN_TTL,
                                                 algorithm: NamedStrategiesShop::ALGORITHM, secret: NamedStrategiesShop::ADMIN_SECRET,
                                                 clock: clock)
  end

  def foreign_token
    Boto::Security::Token.issue({ sub: "root" }, expires_in: NamedStrategiesShop::TOKEN_TTL,
                                                 algorithm: NamedStrategiesShop::ALGORITHM, secret: NamedStrategiesShop::OTHER_SECRET)
  end

  def get(path, token: nil) = request("GET", path, token: token)

  def request(verb, path, token: nil)
    env = token ? { "HTTP_AUTHORIZATION" => "Bearer #{token}" } : {}
    @mock.request(verb, path, env)
  end
end
