# frozen_string_literal: true

require "test_helper"

class WebSocketSocketAllocationTest < Minitest::Test
  WARMUP_RUNS = 3
  ALLOCATION_WINDOWS = 3
  MESSAGE = Class.new(Boto::Schema) { field :text, String }
  STATUS = Class.new(Boto::Schema) { field :status, String }
  Contract = Struct.new(:receives, :sends)
  FRAME = '{"event":"message","data":{"text":"hi"},"id":7}'

  # Accepts every write and keeps nothing, so the count is the socket's own.
  class SilentFrames
    def initialize(text = nil)
      @text = text
    end

    def read = @text.tap { @text = nil }

    # The frames contract returns a boolean; the constant answer is the point of this fake.
    def write(_text) = true # rubocop:disable Naming/PredicateMethod

    def close(_code); end
  end

  def socket(frames)
    contract = Contract.new({ message: MESSAGE }.freeze, { status: STATUS }.freeze)
    Boto::WebSocket::Socket.new(frames:, contract:, route: "/chat", deadline: 1000.0, clock: -> { 0.0 })
  end

  def allocations
    before = GC.stat(:total_allocated_objects)
    yield
    GC.stat(:total_allocated_objects) - before
  end

  def measure_allocations(&)
    WARMUP_RUNS.times(&)
    Array.new(ALLOCATION_WINDOWS) { allocations(&) }.last
  end

  def test_emit_allocates_a_bounded_number_of_objects
    emitter = socket(SilentFrames.new)
    count = measure_allocations { emitter.emit(:status, { status: "ok" }, id: 7) }

    assert_operator count, :<=, 12
  end

  def test_each_allocates_a_bounded_number_of_objects_per_message
    count = measure_allocations do
      socket(SilentFrames.new(FRAME)).each { |_message| nil }
    end

    assert_operator count, :<=, 40
  end
end
