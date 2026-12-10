# frozen_string_literal: true

require "test_helper"

module OpenAPIRedirectTestShop
  class StatusSchema < Boto::Schema
    field :state, String
  end

  class Enter < Boto::Endpoint
    post "/session"
    redirects
  end

  class EnterAndReturn < Boto::Endpoint
    post "/checkout"
    redirects
    returns StatusSchema
  end

  class Ping < Boto::Endpoint
    get "/ping"
  end
end

class OpenAPIRedirectTest < Minitest::Test
  LOCATION = "Location"

  def setup
    app = Boto::App.new(namespace: OpenAPIRedirectTestShop, error_output: StringIO.new)
    @doc = Boto::OpenAPI.generate(app, title: "Shop API", version: "1.0.0")
  end

  def test_redirect_operation_documents_303_with_location_header
    response = operation("/session", "post")["responses"]["303"]

    assert_equal "See Other", response["description"]
    assert_equal({ "description" => "Where the client goes: the path given to redirect_to.",
                   "schema" => { "type" => "string" } },
                 response["headers"][LOCATION])
  end

  def test_redirect_operation_carries_the_extension
    assert_equal true, operation("/session", "post")["x-boto-redirect"]
  end

  def test_redirect_with_returns_documents_both_responses
    responses = operation("/checkout", "post")["responses"]

    assert_equal "See Other", responses["303"]["description"]
    assert responses.values.first["content"], "the returns response keeps its body"
  end

  def test_plain_endpoint_has_no_redirect_documentation
    plain = operation("/ping", "get")

    refute_includes plain["responses"].keys, "303"
    refute_includes plain, "x-boto-redirect"
  end

  private

  def operation(path, verb)
    @doc["paths"].fetch(path).fetch(verb)
  end
end
