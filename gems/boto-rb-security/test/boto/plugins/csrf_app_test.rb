# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"

# :csrf inside a real Boto::App: `skip` reaches only the endpoint that declares it.
module CsrfAppTestRoutes
  # Stands in for a page: renders the masked token the way boto_head does.
  class Page < Boto::Middleware
    def call(env)
      return call_next(env) unless env["PATH_INFO"] == "/page"

      [200, {}, [Boto::Plugins::Csrf.token(env)]]
    end
  end

  class Orders < Boto::Endpoint
    post "/orders"

    def call = { ok: true }
  end

  class Webhook < Boto::Endpoint
    post "/webhook"
    skip :csrf

    def call = { ok: true }
  end
end

class Boto::Plugins::CsrfAppTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-secret"
  TOKEN_HEADER = "HTTP_X_CSRF_TOKEN"

  def test_skip_lets_the_webhook_through_while_the_other_endpoint_stays_protected
    app = build_app
    cookie = session_of(app)

    assert_equal 403, post(app, "/orders", cookie).status
    assert_equal 200, post(app, "/webhook", cookie).status
  end

  def test_token_from_the_page_is_accepted_by_the_protected_endpoint
    app = build_app
    page = Rack::MockRequest.new(app).get("/page")

    assert_equal 200, post(app, "/orders", cookie_of(page), TOKEN_HEADER => page.body).status
  end

  def test_a_large_multipart_body_without_a_token_is_too_large_under_the_app_upload_limit
    app = build_app(upload_max_size: 1024).tap(&:start) # start hands the app (and its limit) to the plugins
    input = ["--B", %(Content-Disposition: form-data; name="file"; filename="a.bin"), "", "x" * 4096, "--B--", ""]
    headers = { "CONTENT_TYPE" => "multipart/form-data; boundary=B", input: input.join("\r\n") }

    assert_equal 413, post(app, "/orders", session_of(app), headers).status
  end

  def test_a_malformed_multipart_body_without_a_token_is_a_bad_request
    headers = { "CONTENT_TYPE" => "multipart/form-data; boundary=B", input: "not multipart" }

    assert_equal 400, post(build_app, "/orders", session_of(build_app), headers).status
  end

  private

  def build_app(**)
    sessions = Boto::Plugins::Sessions.new(env_name: "test", env: { "BOTO_SECRET_KEY" => SECRET }, secure: false)
    csrf = Boto::Plugins::Csrf.new(env_name: "test")
    Boto::App.new(namespace: CsrfAppTestRoutes, plugins: [sessions, csrf], middlewares: [[CsrfAppTestRoutes::Page, {}]],
                  env_name: "test", error_output: StringIO.new, **)
  end

  def session_of(app) = cookie_of(Rack::MockRequest.new(app).get("/page"))

  def cookie_of(response) = response.headers["set-cookie"].to_s.split("\n").first.split("; ", 2).first

  def post(app, path, cookie, headers = {})
    Rack::MockRequest.new(app).post(path, { "HTTP_COOKIE" => cookie }.merge(headers))
  end
end
