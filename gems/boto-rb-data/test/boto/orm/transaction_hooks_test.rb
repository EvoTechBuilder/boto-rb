# frozen_string_literal: true

require "test_helper"

module TransactionHooksShop
  Item = Data.define(:id, :name)
  class Boom < StandardError
  end

  class ItemRepository < Boto::Repository
    entity Item
    table :hook_items
  end
end

class TransactionHooksTest < Minitest::Test
  class Boom < StandardError
  end

  def setup
    @pool = MemoryPool.open("CREATE TABLE tx_items (id INTEGER PRIMARY KEY)")
    @log = []
  end

  def teardown
    @pool.disconnect
  end

  def test_after_commit_runs_in_registration_order_after_the_block
    @pool.transaction do
      @pool.after_commit { @log << :first }
      @pool.after_commit { @log << :second }

      assert_empty @log
    end

    assert_equal %i[first second], @log
  end

  def test_after_commit_runs_after_the_commit_with_the_connection_released
    seen = nil
    @pool.transaction do
      @pool.execute("INSERT INTO tx_items (id) VALUES (1)")
      @pool.after_commit { seen = [rows, @pool.stats[:in_use]] }
    end

    assert_equal [[[1]], 0], seen
  end

  def test_after_commit_is_not_run_on_rollback
    assert_raises(Boom) do
      @pool.transaction do
        @pool.after_commit { @log << :commit }
        raise Boom
      end
    end

    assert_empty @log
  end

  def test_after_rollback_runs_after_the_rollback
    seen = nil
    assert_raises(Boom) do
      @pool.transaction do
        @pool.execute("INSERT INTO tx_items (id) VALUES (1)")
        @pool.after_rollback { seen = rows }
        raise Boom
      end
    end

    assert_equal [], seen
  end

  def test_after_rollback_is_not_run_on_commit
    @pool.transaction { @pool.after_rollback { @log << :rollback } }

    assert_empty @log
  end

  def test_hooks_outside_a_transaction
    @pool.after_commit { @log << :now }
    @pool.after_rollback { @log << :never }

    assert_equal [:now], @log
  end

  def test_after_commit_outside_a_transaction_runs_with_no_transaction_open
    @pool.after_commit { @log << @pool.current_hold.nil? }

    assert_equal [true], @log
  end

  def test_nested_transaction_without_savepoint_commits_with_the_outer_one
    @pool.transaction do
      @pool.transaction { @pool.after_commit { @log << :inner } }

      assert_empty @log
    end

    assert_equal [:inner], @log
  end

  def test_nested_transaction_without_savepoint_rolls_back_with_the_outer_one
    assert_raises(Boom) do
      @pool.transaction do
        @pool.transaction { @pool.after_rollback { @log << :rolled_back } }
        raise Boom
      end
    end

    assert_equal [:rolled_back], @log
  end

  def test_rolled_back_savepoint_runs_its_rollbacks_and_drops_its_commits
    @pool.transaction do
      @pool.after_commit { @log << :outer }
      assert_raises(Boom) do
        @pool.transaction(savepoint: true) do
          @pool.after_commit { @log << :inner_commit }
          @pool.after_rollback { @log << :inner_rollback }
          raise Boom
        end
      end

      assert_equal [:inner_rollback], @log
    end

    assert_equal %i[inner_rollback outer], @log
  end

  def test_released_savepoint_hands_its_hooks_to_the_level_around_it
    @pool.transaction do
      @pool.after_commit { @log << :outer_first }
      @pool.transaction(savepoint: true) { @pool.after_commit { @log << :inner } }

      assert_empty @log
      @pool.after_commit { @log << :outer_last }
    end

    assert_equal %i[outer_first inner outer_last], @log
  end

  def test_failing_after_commit_lets_the_others_run_and_raises_the_first_error
    error = assert_raises(KeyError) do
      @pool.transaction do
        @pool.after_commit { raise KeyError, "first" }
        @pool.after_commit { @log << :second }
        @pool.after_commit { raise ArgumentError, "third" }
      end
    end

    assert_equal "first", error.message
    assert_equal [:second], @log
  end

  def test_failing_after_rollback_is_logged_and_the_original_error_is_raised
    output = StringIO.new
    pool = MemoryPool.open(error_output: output)
    assert_raises(Boom) do
      pool.transaction do
        pool.after_rollback { raise KeyError, "hook" }
        pool.after_rollback { @log << :second }
        raise Boom
      end
    end

    assert_equal [:second], @log
    lines = output.string.lines
    assert_equal "boto: after_rollback failed: KeyError: hook\n", lines.first
    assert_match(/transaction_hooks_test\.rb:\d+/, lines[1])
  ensure
    pool&.disconnect
  end

  private

  def rows
    @pool.select("SELECT id FROM tx_items ORDER BY id")
  end
end

class TransactionHooksRepositoryTest < Minitest::Test
  REPO = TransactionHooksShop::ItemRepository

  def setup
    @pool = MemoryPool.open("CREATE TABLE hook_items (id INTEGER PRIMARY KEY, name TEXT)")
    Boto::Database::Connections.register(TransactionHooksShop, @pool)
    REPO.prepare!(@pool)
    @log = []
  end

  def teardown
    Boto::Database::Connections.unregister(TransactionHooksShop)
    @pool.disconnect
  end

  def test_repository_hooks_run_after_its_transaction_commits
    REPO.transaction do
      REPO.after_commit { @log << :commit }

      assert_empty @log
    end

    assert_equal [:commit], @log
  end

  def test_instance_registers_the_same_hook_as_the_class
    REPO.transaction do
      REPO.new.after_commit { @log << :instance }
    end

    assert_equal [:instance], @log
  end

  def test_direct_hook_inside_test_transaction_runs_at_once
    REPO.test_transaction do
      REPO.after_commit { @log << :now }
      REPO.after_rollback { @log << :never }

      assert_equal [:now], @log
    end

    assert_equal [:now], @log
  end

  def test_transaction_inside_test_transaction_runs_its_hooks_when_it_ends
    REPO.test_transaction do
      REPO.transaction do
        REPO.after_commit { @log << :commit }
        REPO.create(name: "Caneca")
      end

      assert_equal [:commit], @log
    end
  end

  def test_failed_transaction_inside_test_transaction_runs_its_rollback_hooks
    REPO.test_transaction do
      assert_raises(TransactionHooksShop::Boom) do
        REPO.transaction do
          REPO.after_commit { @log << :commit }
          REPO.after_rollback { @log << :rollback }
          raise TransactionHooksShop::Boom
        end
      end

      assert_equal [:rollback], @log
    end
  end
end

class TransactionHooksAllocationTest < Minitest::Test
  ITERATIONS = 1000
  WARMUP_RUNS = 3
  # An empty transaction allocates its fixed objects (options, transaction, hold); a transaction without hooks must
  # not add to them, so the hooks list is built only by the first registration.
  MAX_ALLOCATIONS_PER_TRANSACTION = 10

  def setup
    @pool = MemoryPool.open("CREATE TABLE tx_items (id INTEGER PRIMARY KEY)")
  end

  def teardown
    @pool.disconnect
  end

  def test_transaction_without_hooks_allocates_no_more_than_before
    total = allocations_after_warmup { @pool.transaction { nil } }

    assert_operator total / ITERATIONS, :<=, MAX_ALLOCATIONS_PER_TRANSACTION,
                    "allocated #{total} objects in #{ITERATIONS} transactions"
  end

  private

  def allocations_after_warmup(&)
    WARMUP_RUNS.times { allocations_during { ITERATIONS.times(&) } }
    allocations_during { ITERATIONS.times(&) }
  end
end
