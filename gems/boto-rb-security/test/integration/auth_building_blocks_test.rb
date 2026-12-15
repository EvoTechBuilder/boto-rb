# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"

# A small app with the building blocks of proposal 0039: a JWT strategy that loads the user, password hashing,
# issue_token at login, authorize, and an endpoint rate limit keyed by the body. Constants stay for the whole run;
# each test replaces the repository and binds a fresh ProjectContext.
module AuthBlocksApp
  SECRET = "auth-blocks-test-secret-with-enough-length-0123456789"
  HASH_COST = { n: 2**10, r: 8, p: 1 }.freeze
  TOKEN_TTL = 3600

  User = Struct.new(:id, :email, :password_hash, :admin, keyword_init: true)

  # In-memory users: the "repository" the strategy and the endpoints read.
  class Repository
    def initialize
      @users = {}
      @sequence = 0
    end

    def add(email:, password_hash:, admin:)
      @sequence += 1
      @users[@sequence] = User.new(id: @sequence, email: email, password_hash: password_hash, admin: admin)
    end

    def find(id) = @users[id]

    def find_by_email(email) = @users.each_value.find { |user| user.email == email }

    def delete(id) = @users.delete(id)
  end

  class << self
    attr_accessor :repository
  end

  module Auth
    # The JWT is already verified when authenticate runs; a deleted user answers nil, which is a 401.
    class UserToken < Boto::Authentication::Jwt
      def authenticate(claims) = AuthBlocksApp.repository.find(claims["sub"])
    end
  end

  class RegisterSchema < Boto::Schema
    field :email, String
    field :password, String
  end

  class LoginSchema < Boto::Schema
    field :email, String
    field :password, String
  end

  class Register < Boto::Endpoint
    post "/users"
    skip :auth
    body RegisterSchema

    def call(body:)
      user = AuthBlocksApp.repository.add(email: body.email, admin: false,
                                          password_hash: Boto::Security::Password.hash(body.password, cost: HASH_COST))
      { id: user.id, email: user.email }
    end
  end

  class Login < Boto::Endpoint
    post "/sessions"
    skip :auth
    rate_limit limit: 5, period: 60, key: :email
    body LoginSchema

    def call(body:)
      user = AuthBlocksApp.repository.find_by_email(body.email)
      unauthorized unless user && Boto::Security::Password.verify(body.password, user.password_hash)

      { token: app.plugin(:auth).issue_token({ sub: user.id }, expires_in: TOKEN_TTL) }
    end
  end

  class Me < Boto::Endpoint
    get "/me"

    def call = { email: principal.email }
  end

  class DeleteOrder < Boto::Endpoint
    delete "/orders/:id"
    param :id, Integer
    authorize { |user| user.admin }

    def call(id:) = { id: id, deleted: true }
  end
end

AuthBlocksApp.extend(Boto::ProjectApp::Namespace)

class AuthBuildingBlocksTest < Minitest::Test
  PASSWORD = "correct horse battery"
  EMAIL = "ana@example.com"
  OTHER_EMAIL = "bia@example.com"
  WRONG_PASSWORD = "wrong password"

  def setup
    AuthBlocksApp.repository = AuthBlocksApp::Repository.new
    @ana = add_user(EMAIL)
    @root = add_user("root@example.com", admin: true)
    @mock = Rack::MockRequest.new(build_app)
  end

  def teardown
    AuthBlocksApp.repository = nil
  end

  def test_signup_then_login_returns_a_token
    signup = request("POST", "/users", body: { email: OTHER_EMAIL, password: PASSWORD })
    assert_includes [200, 201], signup.status

    login = login_as(OTHER_EMAIL)
    assert_equal 200, login.status
    assert_equal 3, JSON.parse(login.body)["token"].split(".").size
  end

  def test_me_with_token_returns_the_email
    res = request("GET", "/me", token: token_for(EMAIL))

    assert_equal 200, res.status
    assert_equal({ "email" => EMAIL }, JSON.parse(res.body))
  end

  def test_me_without_token_is_401
    assert_equal 401, request("GET", "/me").status
  end

  def test_me_with_tampered_token_is_401
    assert_equal 401, request("GET", "/me", token: "#{token_for(EMAIL)}x").status
  end

  def test_login_with_wrong_password_is_401
    assert_equal 401, login_as(EMAIL, password: WRONG_PASSWORD).status
  end

  def test_non_admin_gets_403_on_authorize
    assert_equal 403, request("DELETE", "/orders/1", token: token_for(EMAIL)).status
  end

  def test_admin_passes_authorize
    assert_includes [200, 204], request("DELETE", "/orders/1", token: token_for("root@example.com")).status
  end

  def test_five_wrong_logins_block_the_sixth_even_with_the_right_password
    5.times { assert_equal 401, login_as(EMAIL, password: WRONG_PASSWORD).status }

    res = login_as(EMAIL)

    assert_equal 429, res.status
    assert_operator res.headers["retry-after"].to_i, :>, 0
  end

  def test_rate_limit_does_not_block_another_email
    5.times { login_as(EMAIL, password: WRONG_PASSWORD) }
    add_user(OTHER_EMAIL)

    assert_equal 200, login_as(OTHER_EMAIL).status
  end

  def test_valid_token_of_a_deleted_user_is_401
    token = token_for(EMAIL)
    AuthBlocksApp.repository.delete(@ana.id)

    assert_equal 401, request("GET", "/me", token: token).status
  end

  private

  def build_app
    configuration = Boto::Configuration.new(env_name: "production")
                                       .declare_plugin(:rate_limit, limit: 1_000, period: 60, clock: -> { 0 })
                                       .declare_plugin(:auth, strategy: AuthBlocksApp::Auth::UserToken,
                                                              algorithms: %w[HS256], secret: AuthBlocksApp::SECRET)
    bind_namespace(configuration.plugins)
    Boto::App.new(namespace: AuthBlocksApp, plugins: configuration.plugins, env_name: "production",
                  error_output: StringIO.new)
  end

  # What the solution boot does (solution/boot.rb): the endpoints reach the project plugins through `app`.
  def bind_namespace(plugins)
    context = Boto::ProjectContext.new(name: "auth_blocks", env_name: "production", env: Boto::Env.new({}),
                                       plugins: plugins)
    AuthBlocksApp.bind_app(context)
  end

  def add_user(email, admin: false)
    AuthBlocksApp.repository.add(email: email, admin: admin,
                                 password_hash: Boto::Security::Password.hash(PASSWORD, cost: AuthBlocksApp::HASH_COST))
  end

  def login_as(email, password: PASSWORD)
    request("POST", "/sessions", body: { email: email, password: password })
  end

  def token_for(email)
    JSON.parse(login_as(email).body).fetch("token")
  end

  def request(verb, path, body: nil, token: nil)
    env = {}
    env["HTTP_AUTHORIZATION"] = "Bearer #{token}" if token
    if body
      env[:input] = JSON.generate(body)
      env["CONTENT_TYPE"] = "application/json"
    end
    @mock.request(verb, path, env)
  end
end
