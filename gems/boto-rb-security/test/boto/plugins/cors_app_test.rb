# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"

# :cors inside a real Boto::App: its headers must reach error responses raised by the code it wraps.
module CorsAppTestRoutes
  class Maintenance < Boto::Middleware
    def call(_env) = raise(Boto::Error::ServiceUnavailable)
  end

  class Broken < Boto::Middleware
    def call(_env) = raise("boom")
  end

  class Show < Boto::Endpoint
    get "/orders"
    def call = { ok: true }
  end
end

class Boto::Plugins::CorsAppTest < Minitest::Test
  ORIGIN = "https://painel.loja.com"
  ALLOW_ORIGIN = "access-control-allow-origin"

  def test_cors_headers_reach_a_boto_error_raised_by_a_project_middleware
    response = get_orders(CorsAppTestRoutes::Maintenance)

    assert_equal [503, ORIGIN], [response.status, response.headers[ALLOW_ORIGIN]]
  end

  def test_cors_headers_reach_the_500_of_a_project_middleware
    response = get_orders(CorsAppTestRoutes::Broken)

    assert_equal [500, ORIGIN], [response.status, response.headers[ALLOW_ORIGIN]]
  end

  private

  def get_orders(middleware)
    cors = Boto::Plugins::Cors.new(env_name: "test", origins: [ORIGIN])
    app = Boto::App.new(namespace: CorsAppTestRoutes, plugins: [cors], middlewares: [[middleware, {}]],
                        env_name: "test", error_output: StringIO.new)
    Rack::MockRequest.new(app).get("/orders", "HTTP_ORIGIN" => ORIGIN)
  end
end
