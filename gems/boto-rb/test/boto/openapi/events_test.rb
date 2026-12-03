# frozen_string_literal: true

require "test_helper"

module OpenAPIEventsTestShop
  class StatusSchema < Boto::Schema
    field :state, String
  end

  class ItemSchema < Boto::Schema
    field :sku, String
  end

  class Ping < Boto::Endpoint
    get "/ping"
    returns StatusSchema
  end

  class Track < Boto::Endpoint
    get "/orders/:id/events"
    param :id, Integer
    events status: StatusSchema, item: ItemSchema
  end
end

class OpenAPIEventsTest < Minitest::Test
  REF_PREFIX = "#/components/schemas/"
  STREAM_CONTENT = "text/event-stream"
  PROBLEM_CONTENT = "application/problem+json"

  def setup
    app = Boto::App.new(namespace: OpenAPIEventsTestShop, error_output: StringIO.new)
    @doc = Boto::OpenAPI.generate(app, title: "Shop API", version: "1.0.0")
  end

  def test_events_operation_answers_one_of_the_event_refs
    response = operation("/orders/{id}/events", "get")["responses"]["200"]

    assert_equal "Server-sent events", response["description"]
    assert_equal({ "oneOf" => [{ "$ref" => "#{REF_PREFIX}StatusSchema" }, { "$ref" => "#{REF_PREFIX}ItemSchema" }] },
                 response["content"][STREAM_CONTENT]["schema"])
    assert_equal [STREAM_CONTENT], response["content"].keys
  end

  def test_events_are_listed_by_name_in_declaration_order
    extension = operation("/orders/{id}/events", "get")["x-boto-events"]

    assert_equal({ "status" => { "$ref" => "#{REF_PREFIX}StatusSchema" }, "item" => { "$ref" => "#{REF_PREFIX}ItemSchema" } },
                 extension)
    assert_equal %w[status item], extension.keys
  end

  def test_event_schemas_are_registered_as_components
    schemas = @doc["components"]["schemas"]

    assert_equal OpenAPIEventsTestShop::StatusSchema.json_schema, schemas["StatusSchema"]
    assert_equal OpenAPIEventsTestShop::ItemSchema.json_schema, schemas["ItemSchema"]
  end

  def test_events_operation_documents_429_and_503_as_problems
    responses = operation("/orders/{id}/events", "get")["responses"]

    assert_equal "Too Many Requests", responses["429"]["description"]
    assert_equal "Service Unavailable", responses["503"]["description"]
    assert_equal({ "$ref" => "#{REF_PREFIX}Problem" }, responses["503"]["content"][PROBLEM_CONTENT]["schema"])
  end

  def test_plain_endpoint_gets_no_stream_documentation
    plain = operation("/ping", "get")

    refute_includes plain, "x-boto-events"
    assert_equal %w[200], plain["responses"].keys
    assert_equal ["application/json"], plain["responses"]["200"]["content"].keys
  end

  private

  def operation(path, verb)
    @doc["paths"].fetch(path).fetch(verb)
  end
end
