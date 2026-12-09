# frozen_string_literal: true

require "test_helper"

module OpenAPICookiesTestShop
  class Orders < Boto::Endpoint
    get "/orders"
    param :page, Integer
    cookie :visitor
  end

  class Refresh < Boto::Endpoint
    post "/auth/refresh"
    cookie :refresh_token
    sets_cookie :refresh_token, path: "/auth", same_site: :strict
  end

  class Session < Boto::Endpoint
    post "/auth/session"
    sets_cookie :refresh_token, path: "/auth", same_site: :strict
    sets_cookie :visitor, secure: true, same_site: :none, http_only: false
  end

  class Logout < Boto::Endpoint
    delete "/auth/session"
    status 204
    sets_cookie :refresh_token, path: "/auth", same_site: :strict
  end

  class Ping < Boto::Endpoint
    get "/ping"
  end
end

class OpenAPICookiesTest < Minitest::Test
  COOKIE_IN = "cookie"
  SET_COOKIE = "Set-Cookie"

  def setup
    app = Boto::App.new(namespace: OpenAPICookiesTestShop, error_output: StringIO.new)
    @doc = Boto::OpenAPI.generate(app, title: "Shop API", version: "1.0.0")
  end

  def test_read_cookie_is_an_optional_cookie_parameter
    parameters = operation("/orders", "get")["parameters"]

    assert_includes parameters, {
      "name" => "visitor", "in" => COOKIE_IN, "required" => false, "schema" => { "type" => "string" }
    }
  end

  def test_query_and_cookie_parameters_both_appear_in_declaration_order
    parameters = operation("/orders", "get")["parameters"]

    assert_equal %w[query cookie], parameters.map { |parameter| parameter["in"] }
    assert_equal %w[page visitor], parameters.map { |parameter| parameter["name"] }
  end

  def test_written_cookie_becomes_set_cookie_header_with_effective_attributes
    headers = operation("/auth/refresh", "post")["responses"]["200"]["headers"]

    assert_equal({ "description" => "refresh_token; HttpOnly; SameSite=Strict; Path=/auth",
                   "schema" => { "type" => "string" } },
                 headers[SET_COOKIE])
  end

  def test_each_written_cookie_gets_its_own_line_with_declared_secure
    description = operation("/auth/session", "post")["responses"]["200"]["headers"][SET_COOKIE]["description"]

    assert_equal "refresh_token; HttpOnly; SameSite=Strict; Path=/auth\nvisitor; Secure; SameSite=None; Path=/",
                 description
  end

  def test_secure_is_left_out_when_not_declared
    description = operation("/auth/refresh", "post")["responses"]["200"]["headers"][SET_COOKIE]["description"]

    refute_includes description, "Secure"
  end

  def test_set_cookie_header_is_documented_on_204_too
    response = operation("/auth/session", "delete")["responses"]["204"]

    assert_equal "refresh_token; HttpOnly; SameSite=Strict; Path=/auth",
                 response["headers"][SET_COOKIE]["description"]
  end

  def test_cookie_operations_carry_the_extension
    assert_equal true, operation("/auth/refresh", "post")["x-boto-cookies"]
    assert_equal true, operation("/orders", "get")["x-boto-cookies"]
  end

  def test_plain_endpoint_has_no_cookie_documentation
    plain = operation("/ping", "get")

    refute_includes plain, "parameters"
    refute_includes plain, "x-boto-cookies"
    refute_includes plain["responses"]["200"], "headers"
  end

  private

  def operation(path, verb)
    @doc["paths"].fetch(path).fetch(verb)
  end
end
