# frozen_string_literal: true

require "test_helper"

module EndpointSocketTestSchemas
  class MessageSchema < Boto::Schema
    field :text, String
  end

  class OrderSchema < Boto::Schema
    field :id, Integer
  end
end

class Boto::EndpointSocketTest < Minitest::Test
  MESSAGE = EndpointSocketTestSchemas::MessageSchema
  ORDER = EndpointSocketTestSchemas::OrderSchema

  def test_socket_declares_the_contract_of_each_direction
    endpoint = Class.new(Boto::Endpoint) { socket receives: { message: MESSAGE }, sends: { order: ORDER } }

    assert_predicate endpoint, :socket?
    assert_instance_of Boto::WebSocket::Contract, endpoint.socket_contract
    assert_equal({ message: MESSAGE }, endpoint.socket_contract.receives)
    assert_equal({ order: ORDER }, endpoint.socket_contract.sends)
  end

  def test_socket_contract_is_frozen
    endpoint = Class.new(Boto::Endpoint) { socket receives: { message: MESSAGE }, sends: { order: ORDER } }

    assert_predicate endpoint.socket_contract, :frozen?
    assert_predicate endpoint.socket_contract.receives, :frozen?
    assert_predicate endpoint.socket_contract.sends, :frozen?
  end

  def test_sends_defaults_to_empty
    endpoint = Class.new(Boto::Endpoint) { socket receives: { message: MESSAGE } }

    assert_empty endpoint.socket_contract.sends
  end

  def test_string_names_become_symbols
    endpoint = Class.new(Boto::Endpoint) { socket receives: { "message" => MESSAGE }, sends: { "order" => ORDER } }

    assert_equal [:message], endpoint.socket_contract.receives.keys
    assert_equal [:order], endpoint.socket_contract.sends.keys
  end

  def test_same_name_in_both_directions_is_allowed
    endpoint = Class.new(Boto::Endpoint) { socket receives: { message: MESSAGE }, sends: { message: MESSAGE } }

    assert_equal [:message], endpoint.socket_contract.receives.keys
    assert_equal [:message], endpoint.socket_contract.sends.keys
  end

  def test_endpoint_without_socket_has_no_contract
    endpoint = Class.new(Boto::Endpoint)

    refute_predicate endpoint, :socket?
    assert_nil endpoint.socket_contract
  end

  def test_socket_twice_raises
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) do
        socket receives: { message: MESSAGE }
        socket receives: { order: ORDER }
      end
    end

    assert_equal "socket already declared", error.message
  end

  def test_empty_receives_raises
    error = assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { socket receives: {} } }

    assert_equal Boto::Endpoint::SOCKET_RECEIVES_MESSAGE, error.message
  end

  def test_receives_and_sends_that_are_not_hashes_raise
    [nil, [MESSAGE], "message"].each do |value|
      assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { socket receives: value } }
      assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { socket receives: { message: MESSAGE }, sends: value } }
    end
  end

  def test_same_name_twice_in_one_direction_raises
    assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) { socket receives: { "message" => MESSAGE, message: MESSAGE } }
    end
    assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) { socket receives: { message: MESSAGE }, sends: { "order" => ORDER, order: ORDER } }
    end
  end

  def test_reserved_boto_event_names_raise
    error = assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { socket receives: { boto_end: MESSAGE } } }

    assert_equal "event name :boto_end must be snake_case and must not start with boto", error.message
  end

  def test_non_schema_values_raise
    error = assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { socket receives: { message: String } } }

    assert_equal "event message must be a Boto::Schema subclass", error.message
  end

  def test_socket_conflicts_with_each_declaration_in_both_orders
    declarations = [
      proc { events status: MESSAGE },
      proc { returns MESSAGE },
      proc { body MESSAGE },
      proc { status 201 },
      proc { redirects }
    ]

    declarations.each do |declaration|
      assert_socket_conflict_before(declaration)
      assert_socket_conflict_after(declaration)
    end
  end

  def test_socket_conflict_message
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Endpoint) do
        returns MESSAGE
        socket receives: { message: MESSAGE }
      end
    end

    assert_equal "socket cannot be combined with events, returns, body, status or redirects", error.message
  end

  def test_compile_compiles_socket_schemas
    endpoint = Class.new(Boto::Endpoint) do
      get "/rooms/:id/live"
      socket receives: { message: MESSAGE }, sends: { order: ORDER }
    end

    assert_same endpoint, endpoint.compile!
  end

  def test_compile_refuses_socket_on_a_route_that_is_not_get
    endpoint = Class.new(Boto::Endpoint) do
      post "/rooms/:id/live"
      socket receives: { message: MESSAGE }
    end

    error = assert_raises(ArgumentError) { endpoint.compile! }

    assert_equal "socket needs a get route", error.message
  end

  def test_connect_returns_pending_with_subscriptions_and_block
    block = proc { |socket| socket }
    pending = Class.new(Boto::Endpoint).new.send(:connect, :room, :alerts, &block)

    assert_instance_of Boto::WebSocket::Pending, pending
    assert_equal %i[room alerts], pending.subscriptions
    assert_same block, pending.block
  end

  def test_connect_without_block_raises
    error = assert_raises(ArgumentError) { Class.new(Boto::Endpoint).new.send(:connect, :room) }

    assert_equal Boto::Endpoint::CONNECT_BLOCK_MESSAGE, error.message
  end

  def test_pending_is_a_stream_pending
    assert_operator Boto::WebSocket::Pending, :<, Boto::Stream::Pending
  end

  private

  def assert_socket_conflict_before(declaration)
    endpoint = Class.new(Boto::Endpoint)
    endpoint.socket(receives: { message: MESSAGE })

    error = assert_raises(ArgumentError) { endpoint.class_eval(&declaration) }

    assert_equal Boto::Endpoint::SOCKET_CONFLICT_MESSAGE, error.message
  end

  def assert_socket_conflict_after(declaration)
    endpoint = Class.new(Boto::Endpoint)
    endpoint.class_eval(&declaration)

    error = assert_raises(ArgumentError) { endpoint.socket(receives: { message: MESSAGE }) }

    assert_equal Boto::Endpoint::SOCKET_CONFLICT_MESSAGE, error.message
  end
end
