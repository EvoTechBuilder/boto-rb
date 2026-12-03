# frozen_string_literal: true

require "test_helper"

class InProcessTest < Minitest::Test
  InProcess = Boto::Telemetry::Delivery::InProcess

  Receiver = Struct.new(:received) do
    def ingest(batch, received_at:)
      received << [batch, received_at]
    end
  end

  # InProcess keeps one receiver for the whole process, so each test starts and ends without one.
  def setup
    clear
  end

  def teardown
    clear
  end

  def test_deliver_hands_the_batch_to_the_registered_receiver
    receiver = Receiver.new([])
    InProcess.register(receiver)
    at = Time.utc(2026, 12, 1, 12, 0, 0)

    InProcess.deliver({ version: 1 }, received_at: at)

    assert_equal [[{ version: 1 }, at]], receiver.received
  end

  def test_deliver_without_a_receiver_does_nothing
    assert_nil InProcess.receiver
    assert_nil InProcess.deliver({ version: 1 })
  end

  def test_unregister_removes_only_that_receiver
    current = Receiver.new([])
    InProcess.register(current)

    InProcess.unregister(Receiver.new([]))
    assert_same current, InProcess.receiver

    InProcess.unregister(current)
    assert_nil InProcess.receiver
  end

  def test_register_replaces_the_receiver
    first = Receiver.new([])
    second = Receiver.new([])
    InProcess.register(first)
    InProcess.register(second)

    assert_same second, InProcess.receiver
  end

  private

  def clear
    InProcess.unregister(InProcess.receiver) if InProcess.receiver
  end
end
