# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class PoolAllocationTest < Minitest::Test
  ITERATIONS = 1000
  WARMUP_RUNS = 3
  # Checkout and checkin of a warm connection must not allocate: the queue and the connections are built once.
  # Per call, so the single object the measurement itself leaves over (once per run) does not count.
  MAX_ALLOCATIONS_PER_CHECKOUT = 0

  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "alloc.sqlite3")
    @pool = Boto::Orm.connect("sqlite:#{@path}", size: 2)
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@dir)
  end

  def test_with_connection_allocates_nothing
    total = allocations_after_warmup { @pool.with_connection { nil } }

    assert_equal MAX_ALLOCATIONS_PER_CHECKOUT, total / ITERATIONS,
                 "allocated #{total} objects in #{ITERATIONS} checkouts"
  end

  def test_with_connection_inside_a_transaction_allocates_nothing
    total = @pool.transaction { allocations_after_warmup { @pool.with_connection { nil } } }

    assert_equal MAX_ALLOCATIONS_PER_CHECKOUT, total / ITERATIONS,
                 "allocated #{total} objects in #{ITERATIONS} checkouts"
  end

  def test_execute_without_subscribers_allocates_what_the_adapter_does
    adapter = Boto::Orm::Adapters::Sqlite.connect(database: @path)
    direct = allocations_after_warmup { adapter.execute("SELECT 1") }
    pooled = allocations_after_warmup { @pool.execute("SELECT 1") }

    assert_equal direct / ITERATIONS, pooled / ITERATIONS,
                 "the pool added #{pooled - direct} objects in #{ITERATIONS} executes"
  ensure
    adapter&.close
  end

  private

  # The first runs pay for lazy state (fiber locals, statement cache); only a later run is counted.
  def allocations_after_warmup(&)
    WARMUP_RUNS.times { allocations_during { ITERATIONS.times(&) } }
    allocations_during { ITERATIONS.times(&) }
  end
end
