# frozen_string_literal: true

require "test_helper"

class WebSocketInboundTest < Minitest::Test
  MESSAGE = Class.new(Boto::Schema) { field :text, String }
  OPTIONAL = Class.new(Boto::Schema) { field :note, String, required: false }
  RECEIVES = { message: MESSAGE, ping: OPTIONAL }.freeze

  def inbound = Boto::WebSocket::Inbound.new(RECEIVES)

  def test_a_declared_event_becomes_a_message
    message = inbound.call('{"event":"message","data":{"text":"hi"},"id":3}')

    assert_instance_of Boto::WebSocket::Message, message
    assert_equal :message, message.event
    assert_equal "hi", message.data.text
    assert_equal 3, message.id
  end

  def test_an_undeclared_event_is_a_rejection
    rejection = inbound.call('{"event":"nope","data":{}}')

    assert_instance_of Boto::WebSocket::Inbound::Rejection, rejection
    assert_equal "nope", rejection.event
    assert_equal [{ param: "event", message: "is not declared" }], rejection.errors
  end

  def test_invalid_data_is_a_rejection_with_the_errors
    rejection = inbound.call('{"event":"message","data":{"text":1}}')

    assert_equal ["text"], rejection.errors.map { |error| error[:param] }
  end

  def test_text_that_is_not_an_event_object_is_nil
    ["{nope", "[1]", '{"event":1}'].each { |text| assert_nil inbound.call(text), text }
  end

  def test_an_invalid_id_is_dropped
    message = inbound.call('{"event":"message","data":{"text":"a"},"id":[1]}')

    assert_nil message.id
  end

  def test_a_missing_data_is_coerced_from_an_empty_object
    assert_nil inbound.call('{"event":"ping"}').data.note
  end
end
