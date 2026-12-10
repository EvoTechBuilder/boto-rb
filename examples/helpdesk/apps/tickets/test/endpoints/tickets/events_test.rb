# frozen_string_literal: true

require "test_helper"
require "async"

class Tickets::Tickets::EventsTest < Minitest::Test
  # How long the stream gets to write what was published before the test gives up and closes it.
  WAIT_SECONDS = 2.0
  POLL_SECONDS = 0.001
  FAR_DEADLINE = 1000.0

  class FakeIO
    attr_reader :text

    def initialize = @text = +""

    def write(chunk)
      @text << chunk
      chunk.bytesize
    end

    def flush = nil
  end

  def setup
    @customer = new_user
    @ticket = new_ticket(customer: @customer)
    @channel = Tickets::Channel.ticket(@ticket.id)
  end

  def test_only_the_customer_and_the_agents_may_subscribe_to_a_ticket
    authorization = Tickets::Tickets::Events.authorization

    assert authorization.call(principal_of(@customer), id: @ticket.id)
    assert authorization.call(principal_of(new_user(role: "agent")), id: @ticket.id)
    refute authorization.call(principal_of(new_user), id: @ticket.id)
  end

  def test_a_stranger_is_403_and_no_token_is_401
    assert_equal 403, http(:get, "/tickets/#{@ticket.id}/events", token: token_for(new_user)).status
    assert_equal 401, http(:get, "/tickets/#{@ticket.id}/events").status
  end

  def test_a_subscriber_gets_the_state_then_only_the_events_after_it
    versions(2)
    io = FakeIO.new
    message = message_data # written here: the publishing fiber has its own database connection

    stream(io, done: -> { io.text.include?("id: 3\n") }) do |publish|
      publish.call(1, :message, message)
      publish.call(2, :ticket, ticket_data)
      publish.call(3, :ticket, ticket_data)
    end

    assert_includes io.text, "id: 2\nevent: state\n"
    assert_includes io.text, "id: 3\nevent: ticket\n"
    refute_includes io.text, "event: message"
  end

  def test_a_client_that_has_the_version_resumes_without_a_new_state
    versions(2)
    io = FakeIO.new

    stream(io, last_id: 2, done: -> { io.text.include?("id: 3\n") }) do |publish|
      publish.call(2, :ticket, ticket_data)
      publish.call(3, :ticket, ticket_data)
    end

    refute_includes io.text, "event: state"
    assert_includes io.text, "id: 3\nevent: ticket\n"
  end

  def test_a_client_behind_the_version_gets_the_state_that_covers_the_gap
    versions(2)
    io = FakeIO.new

    stream(io, last_id: 1, done: -> { io.text.include?("id: 3\n") }) do |publish|
      publish.call(3, :ticket, ticket_data)
    end

    assert_includes io.text, "id: 2\nevent: state\n"
    assert_includes io.text, "id: 3\nevent: ticket\n"
  end

  private

  def versions(count) = count.times { Tickets::ChannelVersionRepository.next_version(@channel) }

  # Opens the stream of the ticket with a writer on io, then runs the publishes in a sibling fiber.
  def stream(io, last_id: nil, done:, &publishes)
    writer = Boto::Stream::Writer.new(io:, events: Tickets::Tickets::Events.event_schemas,
                                      route: "/tickets/#{@ticket.id}/events", heartbeat: 15, deadline: FAR_DEADLINE,
                                      clock: -> { 0.0 }, last_id:)
    pending = Tickets::Tickets::Events.new.call(id: @ticket.id)
    run_stream(pending, writer, done:, &publishes)
  end

  # A sibling fiber publishes through the store and waits until done is true (closing the subscription drops its
  # queue, so closing earlier would lose events), then closes the subscription.
  def run_stream(pending, writer, done:, &publishes)
    subscription = pending.subscriptions.first
    store = Tickets.app.plugin(:pubsub).store
    assert_raises(Boto::Stream::Closed) do
      Sync do |task|
        task.async do
          publishes.call(->(id, event, data) { store.publish(@channel, Boto::PubSub.encode(event, data, id)) })
          wait_for(done)
          subscription.close(:shutdown)
        end
        pending.block.call(writer)
      end
    end
  end

  def wait_for(condition)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + WAIT_SECONDS
    sleep POLL_SECONDS until condition.call || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
  end

  def ticket_data = Tickets::TicketSchema.serialize(@ticket)

  def message_data
    message = Tickets::MessageRepository.create(ticket_id: @ticket.id, author_id: @customer.id, text: "Oi")
    Tickets::MessageSchema.serialize(message)
  end
end
