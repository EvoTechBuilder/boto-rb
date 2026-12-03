# frozen_string_literal: true

require "test_helper"

module EndpointEventsTestSchemas
  class StatusSchema < Boto::Schema
    field :state, String
  end

  class ItemSchema < Boto::Schema
    field :sku, String
  end

  class OrderSchema < Boto::Schema
    field :id, Integer
  end
end

class Boto::EndpointEventsTest < Minitest::Test
  def test_events_declares_the_schema_of_each_event
    endpoint = Class.new(Boto::Endpoint) do
      events status: EndpointEventsTestSchemas::StatusSchema, item: EndpointEventsTestSchemas::ItemSchema
    end

    assert_predicate endpoint, :events?
    assert_equal({ status: EndpointEventsTestSchemas::StatusSchema, item: EndpointEventsTestSchemas::ItemSchema },
                 endpoint.event_schemas)
    assert_predicate endpoint.event_schemas, :frozen?
  end

  def test_string_names_become_symbols
    endpoint = Class.new(Boto::Endpoint) { events "status" => EndpointEventsTestSchemas::StatusSchema }

    assert_equal [:status], endpoint.event_schemas.keys
  end

  def test_endpoint_without_events_has_frozen_empty_hash
    endpoint = Class.new(Boto::Endpoint)

    refute_predicate endpoint, :events?
    assert_same Boto::Endpoint::NO_EVENTS, endpoint.event_schemas
    assert_empty endpoint.event_schemas
    assert_predicate endpoint.event_schemas, :frozen?
  end

  def test_compile_compiles_event_schemas
    endpoint = Class.new(Boto::Endpoint) { events status: EndpointEventsTestSchemas::StatusSchema }

    assert_same endpoint, endpoint.compile!
  end

  def test_events_without_arguments_raises
    error = assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { events } }

    assert_equal "events needs at least one event", error.message
  end

  def test_invalid_event_names_raise
    ["Status", :"1x", :"a-b", "", :Status].each do |name|
      error = assert_raises(ArgumentError) do
        Class.new(Boto::Endpoint) { events name => EndpointEventsTestSchemas::StatusSchema }
      end
      assert_equal "event name #{name.inspect} must be snake_case and must not start with boto", error.message
    end
  end

  def test_reserved_boto_event_names_raise
    %i[boto boto_end].each do |name|
      assert_raises(ArgumentError) do
        Class.new(Boto::Endpoint) { events name => EndpointEventsTestSchemas::StatusSchema }
      end
    end
  end

  def test_non_schema_values_raise
    [String, Integer, Boto::Schema, "StatusSchema", nil].each do |value|
      error = assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { events status: value } }
      assert_equal "event status must be a Boto::Schema subclass", error.message
    end
  end

  def test_declaring_events_twice_raises
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) do
        events status: EndpointEventsTestSchemas::StatusSchema
        events item: EndpointEventsTestSchemas::ItemSchema
      end
    end

    assert_equal "events already declared", error.message
  end

  def test_same_event_name_twice_in_one_call_raises
    assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) do
        events(**{ status: EndpointEventsTestSchemas::StatusSchema, "status" => EndpointEventsTestSchemas::ItemSchema })
      end
    end
  end

  def test_events_after_returns_raises
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) do
        returns EndpointEventsTestSchemas::OrderSchema
        events status: EndpointEventsTestSchemas::StatusSchema
      end
    end

    assert_equal "events cannot be combined with returns, body or status", error.message
  end

  def test_events_after_body_raises
    assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) do
        body EndpointEventsTestSchemas::OrderSchema
        events status: EndpointEventsTestSchemas::StatusSchema
      end
    end
  end

  # A stream always answers 200, so a declared status would make the OpenAPI document lie.
  def test_status_with_events_raises
    assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) do
        events status: EndpointEventsTestSchemas::StatusSchema
        status 201
      end
    end
    assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) do
        status 201
        events status: EndpointEventsTestSchemas::StatusSchema
      end
    end
  end

  def test_returns_after_events_raises
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) do
        events status: EndpointEventsTestSchemas::StatusSchema
        returns EndpointEventsTestSchemas::OrderSchema
      end
    end

    assert_equal "events cannot be combined with returns, body or status", error.message
  end

  def test_body_after_events_raises
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) do
        events status: EndpointEventsTestSchemas::StatusSchema
        body EndpointEventsTestSchemas::OrderSchema
      end
    end

    assert_equal "events cannot be combined with returns, body or status", error.message
  end
end
