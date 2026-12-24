# frozen_string_literal: true

require "test_helper"
require "support/openapi_fixtures"

module OpenAPISocketTestChat
  class AuthorSchema < Boto::Schema
    field :name, String
  end

  class MessageSchema < Boto::Schema
    field :text, String
    field :author, AuthorSchema
  end

  class AckSchema < Boto::Schema
    field :id, Integer
  end

  class Room < Boto::Endpoint
    get "/rooms/:id/socket"
    param :id, Integer
    param :token, String
    socket receives: { message: MessageSchema }, sends: { ack: AckSchema }
  end

  class Listen < Boto::Endpoint
    get "/rooms/:id/listen"
    param :id, Integer
    socket receives: { ping: AckSchema }
  end
end

class OpenAPISocketTest < Minitest::Test
  REF_PREFIX = "#/components/schemas/"
  PROBLEM_CONTENT = "application/problem+json"

  def test_handshake_answers_101_without_content
    response = operation("/rooms/{id}/socket", "get")["responses"]["101"]

    assert_equal({ "description" => "WebSocket" }, response)
  end

  def test_socket_lists_receives_and_sends_by_name
    extension = operation("/rooms/{id}/socket", "get")["x-boto-socket"]

    assert_equal({ "message" => { "$ref" => "#{REF_PREFIX}MessageSchema" } }, extension["receives"])
    assert_equal({ "ack" => { "$ref" => "#{REF_PREFIX}AckSchema" } }, extension["sends"])
  end

  def test_empty_sends_is_an_empty_object
    extension = operation("/rooms/{id}/listen", "get")["x-boto-socket"]

    assert_equal({}, extension["sends"])
  end

  def test_socket_schemas_and_their_nested_schemas_are_components_once
    schemas = doc["components"]["schemas"]

    assert_equal OpenAPISocketTestChat::MessageSchema.json_schema, schemas["MessageSchema"]
    assert_equal OpenAPISocketTestChat::AckSchema.json_schema, schemas["AckSchema"]
    assert_equal OpenAPISocketTestChat::AuthorSchema.json_schema, schemas["AuthorSchema"]
  end

  def test_socket_documents_403_426_429_and_503_as_problems
    responses = operation("/rooms/{id}/socket", "get")["responses"]

    %w[403 426 429 503].each do |code|
      assert_equal({ "$ref" => "#{REF_PREFIX}Problem" }, responses[code]["content"][PROBLEM_CONTENT]["schema"])
    end
    assert_equal "Upgrade Required", responses["426"]["description"]
  end

  def test_socket_keeps_404_for_path_params_and_the_read_input_errors
    responses = operation("/rooms/{id}/socket", "get")["responses"]

    assert_includes responses, "404"
    assert_includes responses, "422"
    assert_includes responses, "400"
  end

  def test_path_and_query_params_are_documented_as_usual
    parameters = operation("/rooms/{id}/socket", "get")["parameters"]

    assert_equal %w[path query], parameters.map { |param| param["in"] }
    assert(parameters.first["required"])
  end

  def test_socket_without_auth_has_no_security_or_unauthorized
    socket = operation("/rooms/{id}/socket", "get")

    refute_includes socket, "security"
    refute_includes socket["responses"], "401"
  end

  def test_authenticated_socket_requires_the_scheme_and_documents_unauthorized
    doc = secured_doc
    socket = doc["paths"].fetch("/rooms/{id}/socket").fetch("get")

    assert_equal [{ "bearer" => [] }], socket["security"]
    assert_equal "Unauthorized", socket["responses"]["401"]["description"]
    assert_equal "Forbidden", socket["responses"]["403"]["description"]
  end

  private

  def operation(path, verb)
    doc["paths"].fetch(path).fetch(verb)
  end

  def doc
    @doc ||= Boto::OpenAPI.generate(
      Boto::App.new(namespace: OpenAPISocketTestChat, error_output: StringIO.new),
      title: "Chat API", version: "1.0.0"
    )
  end

  def secured_doc
    auth = OpenAPIFakes::Auth.new(env_name: "production")
    Boto::OpenAPI.generate(
      Boto::App.new(namespace: OpenAPISocketTestChat, plugins: [auth], error_output: StringIO.new),
      title: "Chat API", version: "1.0.0"
    )
  end
end
