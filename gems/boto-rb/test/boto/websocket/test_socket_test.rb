# frozen_string_literal: true

require "test_helper"

class WebSocketTestSocketTest < Minitest::Test
  MESSAGE = Class.new(Boto::Schema) { field :text, String }
  STATUS = Class.new(Boto::Schema) { field :status, String }
  RECEIVES = { message: MESSAGE }.freeze
  SENDS = { status: STATUS }.freeze

  # An endpoint whose `call` returns `connect(*subscriptions, &block)`, the way a project's endpoint does.
  def endpoint_for(block, subscriptions = [])
    Class.new(Boto::Endpoint) do
      socket receives: RECEIVES, sends: SENDS
      define_method(:call) { |**| connect(*subscriptions, &block) }
    end
  end

  def subscription = Boto::PubSub::Subscription.new(channels: ["c"], queue_size: 10)

  def echo(socket, message) = socket.emit(:status, { status: message.data.text })

  def push(subscription, event, data, id: nil)
    subscription.push(Boto::PubSub::Message.new(channel: "c", event:, data:, id:))
  end

  def test_run_returns_self_and_keeps_the_events_sent_with_symbol_names
    endpoint = endpoint_for(->(socket) { socket.emit(:status, { status: "ok" }) }).new
    test_socket = Boto::WebSocket::TestSocket.new(endpoint.class)

    assert_same test_socket, test_socket.run(endpoint.call)
    assert_equal [[:status, { "status" => "ok" }]], test_socket.sent
    assert_empty test_socket.errors
    assert_equal :end, test_socket.reason
  end

  def test_the_block_reads_the_messages_from_receives
    endpoint = endpoint_for(->(socket) { socket.each { |message| echo(socket, message) } })
    test_socket = Boto::WebSocket::TestSocket.new(endpoint, receives: [[:message, { text: "oi" }]])
    test_socket.run(endpoint.new.call)

    assert_equal [[:status, { "status" => "oi" }]], test_socket.sent
    assert_equal :client, test_socket.reason
  end

  def test_an_invalid_message_is_answered_with_a_boto_error_frame
    endpoint = endpoint_for(->(socket) { socket.each { |message| echo(socket, message) } })
    test_socket = Boto::WebSocket::TestSocket.new(endpoint, receives: [[:message, {}]])
    test_socket.run(endpoint.new.call)

    assert_empty test_socket.sent
    assert_equal "message", test_socket.errors.first["event"]
  end

  def test_messages_already_in_the_subscription_are_relayed
    sub = subscription
    push(sub, :status, { "status" => "a" }, id: 1)
    endpoint = endpoint_for(->(socket) { socket.relay(sub) }, [sub]).new
    test_socket = Boto::WebSocket::TestSocket.new(endpoint.class).run(endpoint.call)

    assert_equal [[:status, { "status" => "a" }]], test_socket.sent
    assert_predicate sub, :closed?
  end

  def test_an_error_in_the_block_reaches_the_test
    endpoint = endpoint_for(->(_socket) { raise "boom" }).new
    test_socket = Boto::WebSocket::TestSocket.new(endpoint.class)

    assert_raises(RuntimeError) { test_socket.run(endpoint.call) }
  end

  def test_an_error_in_a_relayed_message_reaches_the_test
    sub = subscription
    push(sub, :status, { "status" => 1 })
    endpoint = endpoint_for(->(socket) { socket.relay(sub) }, [sub]).new
    test_socket = Boto::WebSocket::TestSocket.new(endpoint.class)

    assert_raises(Boto::Types::Invalid) { test_socket.run(endpoint.call) }
  end

  def test_a_closed_socket_is_swallowed_and_ends_the_run
    endpoint = endpoint_for(->(socket) { socket.close && socket.emit(:status, { status: "late" }) }).new
    test_socket = Boto::WebSocket::TestSocket.new(endpoint.class).run(endpoint.call)

    assert_empty test_socket.sent
    assert_equal :end, test_socket.reason
  end

  def test_a_block_that_ends_closes_with_normal_code
    endpoint = endpoint_for(->(socket) { socket.emit(:status, { status: "ok" }) }).new
    test_socket = Boto::WebSocket::TestSocket.new(endpoint.class).run(endpoint.call)

    assert_equal 1000, test_socket.close_code
  end

  def test_close_with_reconnect_gives_going_away
    endpoint = endpoint_for(->(socket) { socket.close(reconnect: true) }).new
    test_socket = Boto::WebSocket::TestSocket.new(endpoint.class).run(endpoint.call)

    assert_equal 1001, test_socket.close_code
    assert_equal :end, test_socket.reason
  end

  def test_a_class_without_a_socket_is_refused
    plain = Class.new(Boto::Endpoint)

    error = assert_raises(ArgumentError) { Boto::WebSocket::TestSocket.new(plain) }
    assert_match(/has no socket/, error.message)
  end

  def test_run_refuses_what_is_not_a_connect_pending
    endpoint = endpoint_for(->(_socket) {}).new
    test_socket = Boto::WebSocket::TestSocket.new(endpoint.class)

    error = assert_raises(ArgumentError) { test_socket.run(:not_a_pending) }
    assert_equal "#{endpoint.class} must return connect { |socket| ... }", error.message
  end
end
