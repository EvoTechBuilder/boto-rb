# frozen_string_literal: true

require "test_helper"

# The typing flags of a ticket: who may open the socket, what a message publishes and what a tab hears on the channel.
class Tickets::Tickets::TypingTest < Minitest::Test
  def setup
    @customer = new_user
    @ticket = new_ticket(customer: @customer)
    @channel = Tickets::Channel.typing(@ticket.id)
  end

  def test_only_the_customer_and_the_agents_may_open_the_typing_socket
    authorization = Tickets::Tickets::Typing.authorization

    assert authorization.call(principal_of(@customer), id: @ticket.id)
    assert authorization.call(principal_of(new_user(role: "agent")), id: @ticket.id)
    refute authorization.call(principal_of(new_user), id: @ticket.id)
  end

  def test_a_stranger_is403_and_no_token_is401
    assert_equal 403, http(:get, "/tickets/#{@ticket.id}/typing", token: token_for(new_user)).status
    assert_equal 401, http(:get, "/tickets/#{@ticket.id}/typing").status
  end

  def test_a_typing_message_is_published_with_the_id_of_its_sender
    channel = listen(@channel)

    run_socket(@customer, receives: [[:typing, { active: true }]])

    assert_equal({ "user_id" => @customer.id, "active" => true }, next_event(channel).data)
  end

  def test_leaving_publishes_that_the_user_stopped_typing
    channel = listen(@channel)

    run_socket(@customer, receives: [[:typing, { active: true }]])

    assert_equal({ "user_id" => @customer.id, "active" => true }, next_event(channel).data)
    assert_equal({ "user_id" => @customer.id, "active" => false }, next_event(channel).data)
  end

  def test_the_socket_relays_what_another_user_published
    agent = new_user(role: "agent")
    pending = typing_for(@customer).call(id: @ticket.id)
    store.publish(@channel, Boto::PubSub.encode(:typing, { user_id: agent.id, active: true }, nil))

    socket = Boto::WebSocket::TestSocket.new(Tickets::Tickets::Typing)
    socket.run(pending)

    assert_includes socket.sent, [:typing, { "user_id" => agent.id, "active" => true }]
  end

  private

  def store = Tickets.app.plugin(:pubsub).store

  def typing_for(user) = Tickets::Tickets::Typing.new({ Boto::Endpoint::PRINCIPAL_KEY => principal_of(user) })

  def run_socket(user, receives:)
    socket = Boto::WebSocket::TestSocket.new(Tickets::Tickets::Typing, receives:)
    socket.run(typing_for(user).call(id: @ticket.id))
  end
end
