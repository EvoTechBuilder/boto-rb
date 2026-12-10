# frozen_string_literal: true

require "test_helper"
require "async"

class Tasks::Boards::EventsTest < Minitest::Test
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
    @member = new_account
    @board = new_board(member: @member)
    @column = new_column(@board)
    @card = new_card(@board, @column, title: "Login page")
  end

  def test_a_stranger_is_403_and_no_token_is_401
    assert_equal 403, http(:get, "/boards/#{@board.id}/events", account: new_account).status
    assert_equal 401, http(:get, "/boards/#{@board.id}/events").status
  end

  def test_a_member_gets_the_snapshot_then_only_the_events_after_it
    Tasks::BoardRepository.update(@board.id, version: 1)
    pending = Tasks::Boards::Events.new.call(id: @board.id)
    io = FakeIO.new
    writer = build_writer(io)

    run_stream(pending, writer, done: -> { io.text.include?("id: 2\n") }) do |publish|
      publish.call(1, :card_moved, card_data(@card))
      publish.call(2, :card_moved, card_data(@card))
    end

    assert_includes io.text, "id: 1\nevent: status\n"
    assert_includes io.text, "Login page"
    assert_includes io.text, "id: 2\nevent: card_moved\n"
    assert_equal 1, io.text.scan("event: card_moved").size
  end

  private

  def build_writer(io)
    Boto::Stream::Writer.new(io:, events: Tasks::Boards::Events.event_schemas, route: "/boards/#{@board.id}/events",
                             heartbeat: 15, deadline: FAR_DEADLINE, clock: -> { 0.0 })
  end

  # Runs the stream block; a sibling fiber publishes through the store, waits until done is true (Subscription#close
  # drops the queue, so closing earlier would lose events) and closes the subscription.
  def run_stream(pending, writer, done:)
    subscription = pending.subscriptions.first
    channel = Tasks::Boards::Channel.for(@board.id)
    store = Tasks.app.plugin(:pubsub).store
    assert_raises(Boto::Stream::Closed) do
      Sync do |task|
        task.async do
          yield ->(id, event, data) { store.publish(channel, Boto::PubSub.encode(event, data, id)) }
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

  def card_data(card) = Tasks::CardSchema.serialize(card)
end
