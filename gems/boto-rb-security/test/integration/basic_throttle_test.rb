# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"

module BasicThrottleShop
  class Me < Boto::Endpoint
    get "/me"
    def call = principal
  end
end

# :auth with Basic inside a real Boto::App: too many wrong passwords answer 429 with Retry-After.
class BasicThrottleTest < Minitest::Test
  def test_too_many_wrong_passwords_answer_429_with_retry_after
    app = build_app
    2.times { assert_equal 401, get(app, "wrong").status }

    response = get(app, "s3cret")
    assert_equal 429, response.status
    assert_operator response.headers["retry-after"].to_i, :positive?
    assert_equal 200, get(app, "s3cret", remote: "203.0.113.9").status
  end

  private

  def build_app
    config = Boto::Configuration.new(env_name: "production")
                                .declare_plugin(:auth, strategy: :basic, credentials: { "admin" => "s3cret" },
                                                       max_failures: 2)
    Boto::App.new(namespace: BasicThrottleShop, plugins: config.plugins, env_name: "production",
                  error_output: StringIO.new)
  end

  def get(app, password, remote: "203.0.113.7")
    headers = { "REMOTE_ADDR" => remote, "HTTP_AUTHORIZATION" => "Basic #{["admin:#{password}"].pack('m0')}" }
    Rack::MockRequest.new(app).get("/me", headers)
  end
end
