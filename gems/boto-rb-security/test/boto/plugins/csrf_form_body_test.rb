# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"

# :csrf reads the urlencoded form before the routing; a `form: true` endpoint must reuse that read.
module CsrfFormBodyTestRoutes
  # Stands in for a page: renders the masked token the way boto_head does.
  class Page < Boto::Middleware
    def call(env)
      return call_next(env) unless env["PATH_INFO"] == "/page"

      [200, {}, [Boto::Plugins::Csrf.token(env)]]
    end
  end

  class Note < Boto::Schema
    field :title, String
    field :pinned, Boto::Boolean, required: false
  end

  class Notes < Boto::Endpoint
    post "/notes"
    body Note, form: true

    def call(body:) = { title: body.title, pinned: body.pinned }
  end
end

class Boto::Plugins::CsrfFormBodyTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-secret"
  TOKEN_HEADER = "HTTP_X_CSRF_TOKEN"
  FORM_TYPE = "application/x-www-form-urlencoded"

  def test_form_body_is_read_once_by_csrf_and_reused_by_the_endpoint
    app = build_app
    page = Rack::MockRequest.new(app).get("/page")
    token = page.body

    res = post_form(app, "authenticity_token=#{token}&title=Oi&pinned=true", cookie_of(page))

    assert_equal 200, res.status
    assert_equal({ "title" => "Oi", "pinned" => true }, JSON.parse(res.body))
  end

  def test_form_post_without_the_token_is_forbidden
    app = build_app
    cookie = cookie_of(Rack::MockRequest.new(app).get("/page"))

    assert_equal 403, post_form(app, "title=Oi&pinned=true", cookie).status
  end

  def test_token_in_the_header_with_a_form_body_of_fields_only
    app = build_app
    page = Rack::MockRequest.new(app).get("/page")

    res = post_form(app, "title=Oi&pinned=true", cookie_of(page), TOKEN_HEADER => page.body)

    assert_equal 200, res.status
    assert_equal({ "title" => "Oi", "pinned" => true }, JSON.parse(res.body))
  end

  private

  def build_app
    sessions = Boto::Plugins::Sessions.new(env_name: "test", env: { "BOTO_SECRET_KEY" => SECRET }, secure: false)
    csrf = Boto::Plugins::Csrf.new(env_name: "test")
    Boto::App.new(namespace: CsrfFormBodyTestRoutes, plugins: [sessions, csrf],
                  middlewares: [[CsrfFormBodyTestRoutes::Page, {}]], env_name: "test", error_output: StringIO.new)
  end

  def cookie_of(response) = response.headers["set-cookie"].to_s.split("\n").first.split("; ", 2).first

  def post_form(app, input, cookie, headers = {})
    Rack::MockRequest.new(app).post("/notes", { input: input, "CONTENT_TYPE" => FORM_TYPE,
                                                "HTTP_COOKIE" => cookie }.merge(headers))
  end
end
