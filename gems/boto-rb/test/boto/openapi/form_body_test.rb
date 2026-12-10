# frozen_string_literal: true

require "test_helper"

module OpenAPIFormBodyTestShop
  class LoginSchema < Boto::Schema
    field :email, String
    field :password, String
  end

  class Login < Boto::Endpoint
    post "/login"
    body LoginSchema, form: true
  end

  class Register < Boto::Endpoint
    post "/register"
    body LoginSchema
  end
end

class OpenAPIFormBodyTest < Minitest::Test
  JSON_CONTENT = "application/json"
  FORM_CONTENT = "application/x-www-form-urlencoded"

  def setup
    app = Boto::App.new(namespace: OpenAPIFormBodyTestShop, error_output: StringIO.new)
    @doc = Boto::OpenAPI.generate(app, title: "Login API", version: "1.0.0")
  end

  def test_form_body_documents_json_and_urlencoded_with_the_same_schema
    content = request_body("/login", "post")["content"]

    assert_equal [JSON_CONTENT, FORM_CONTENT], content.keys
    assert_equal({ "$ref" => "#/components/schemas/LoginSchema" }, content[FORM_CONTENT]["schema"])
    assert_equal content[JSON_CONTENT], content[FORM_CONTENT]
  end

  def test_plain_body_documents_only_json
    content = request_body("/register", "post")["content"]

    assert_equal [JSON_CONTENT], content.keys
  end

  def test_form_body_stays_required
    assert_equal true, request_body("/login", "post")["required"]
  end

  private

  def request_body(path, verb)
    @doc["paths"].fetch(path).fetch(verb).fetch("requestBody")
  end
end
