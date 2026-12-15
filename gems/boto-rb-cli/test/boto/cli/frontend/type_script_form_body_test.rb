# frozen_string_literal: true

require "test_helper"

# An operation that also takes a form body (form: true) lists urlencoded after JSON; the client keeps sending JSON.
class TypeScriptFormBodyTest < Minitest::Test
  FORM_SCHEMA = { "type" => "object", "required" => %w[name],
                  "properties" => { "name" => { "type" => "string" } } }.freeze
  JSON_CONTENT = { "application/json" => { "schema" => FORM_SCHEMA } }.freeze
  JSON_AND_FORM_CONTENT = JSON_CONTENT.merge("application/x-www-form-urlencoded" => { "schema" => FORM_SCHEMA }).freeze
  NO_CONTENT = { "204" => { "description" => "ok" } }.freeze
  PROBLEM = { "type" => "object", "required" => %w[title status],
              "properties" => { "title" => { "type" => "string" }, "status" => { "type" => "integer" } } }.freeze

  def test_urlencoded_body_next_to_json_generates_the_same_client
    assert_equal files_of(document(JSON_CONTENT)), files_of(document(JSON_AND_FORM_CONTENT))
  end

  def test_the_body_is_still_sent_as_json_when_urlencoded_is_listed
    source = files_of(document(JSON_AND_FORM_CONTENT)).fetch("client.ts")

    assert_includes source, "{ body }"
    refute_includes source, "form: body"
  end

  private

  def document(content)
    operation = { "operationId" => "FormsCreate", "requestBody" => { "required" => true, "content" => content },
                  "responses" => NO_CONTENT }
    { "openapi" => "3.1.0", "info" => { "title" => "pedidos", "version" => "1" },
      "paths" => { "/forms" => { "post" => operation } },
      "components" => { "schemas" => { "Problem" => PROBLEM } } }
  end

  def files_of(document)
    Boto::CLI::Frontend::TypeScriptClient.new(document, ref: "pedidos").files
  end
end
