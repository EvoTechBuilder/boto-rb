# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# Transaction behaviour that must hold on both databases.
module TransactionContract
  def test_commit_keeps_the_rows
    @pool.transaction { @pool.execute("INSERT INTO tx_items (id) VALUES (1)") }

    assert_equal [[1]], @pool.select("SELECT id FROM tx_items")
  end

  def test_exception_rolls_back_and_is_raised_again
    assert_raises(KeyError) do
      @pool.transaction do
        @pool.execute("INSERT INTO tx_items (id) VALUES (1)")
        raise KeyError, "boom"
      end
    end

    assert_empty @pool.select("SELECT id FROM tx_items")
  end

  def test_nested_transaction_joins_the_outer_one
    @pool.transaction do
      @pool.transaction { @pool.execute("INSERT INTO tx_items (id) VALUES (1)") }
      @pool.execute("INSERT INTO tx_items (id) VALUES (2)")
    end

    assert_equal [[1], [2]], @pool.select("SELECT id FROM tx_items ORDER BY id")
  end

  def test_nested_error_without_savepoint_rolls_back_the_whole_transaction
    assert_raises(KeyError) do
      @pool.transaction do
        @pool.execute("INSERT INTO tx_items (id) VALUES (1)")
        @pool.transaction { raise KeyError, "inner" }
      end
    end

    assert_empty @pool.select("SELECT id FROM tx_items")
  end

  def test_savepoint_undoes_only_the_inner_block
    @pool.transaction do
      @pool.execute("INSERT INTO tx_items (id) VALUES (1)")
      assert_raises(KeyError) do
        @pool.transaction(savepoint: true) do
          @pool.execute("INSERT INTO tx_items (id) VALUES (2)")
          raise KeyError, "inner"
        end
      end
    end

    assert_equal [[1]], @pool.select("SELECT id FROM tx_items")
  end

  def test_savepoint_without_outer_transaction_is_a_plain_transaction
    @pool.transaction(savepoint: true) { @pool.execute("INSERT INTO tx_items (id) VALUES (1)") }

    assert_equal [[1]], @pool.select("SELECT id FROM tx_items")
  end

  def test_rollback_always_undoes_a_block_without_error
    @pool.transaction(rollback: :always) { @pool.execute("INSERT INTO tx_items (id) VALUES (1)") }

    assert_empty @pool.select("SELECT id FROM tx_items")
  end

  def test_rollback_always_on_a_savepoint_undoes_only_it
    @pool.transaction do
      @pool.execute("INSERT INTO tx_items (id) VALUES (1)")
      @pool.transaction(savepoint: true, rollback: :always) { @pool.execute("INSERT INTO tx_items (id) VALUES (2)") }
    end

    assert_equal [[1]], @pool.select("SELECT id FROM tx_items")
  end

  def test_transaction_holds_the_connection_for_its_block
    @pool.transaction do
      assert_equal 1, @pool.stats[:in_use]
    end
  end

  def test_nested_isolation_is_refused
    @pool.transaction do
      error = assert_raises(ArgumentError) { @pool.transaction(isolation: :serializable) { nil } }

      assert_includes error.message, "outermost"
    end
  end

  def test_unknown_option_is_refused_with_the_accepted_list
    error = assert_raises(ArgumentError) { @pool.transaction(timeout: 5) { nil } }

    assert_includes error.message, ":timeout"
    assert_includes error.message, "isolation, savepoint, rollback"
  end

  def test_unknown_rollback_value_is_refused
    assert_raises(ArgumentError) { @pool.transaction(rollback: :never) { nil } }
  end

  def test_unknown_isolation_level_is_refused_before_begin
    assert_raises(ArgumentError) { @pool.transaction(isolation: :dirty_read) { nil } }
    assert_equal 0, @pool.stats[:in_use]
  end
end

class SqliteTransactionTest < Minitest::Test
  include TransactionContract

  def setup
    @dir = Dir.mktmpdir
    @pool = Boto::Orm.connect("sqlite:#{File.join(@dir, 'tx.sqlite3')}", size: 2)
    @pool.execute("CREATE TABLE tx_items (id INTEGER PRIMARY KEY)")
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@dir)
  end

  def test_isolation_is_accepted_and_emits_nothing_on_sqlite
    @pool.transaction(isolation: :serializable) { @pool.execute("INSERT INTO tx_items (id) VALUES (1)") }

    assert_equal [[1]], @pool.select("SELECT id FROM tx_items")
  end
end

class PostgresTransactionTest < Minitest::Test
  include TransactionContract

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    @pool.execute("CREATE TABLE IF NOT EXISTS tx_items (id INTEGER PRIMARY KEY)")
    @pool.execute("TRUNCATE tx_items")
  end

  def teardown
    @pool.execute("DROP TABLE IF EXISTS tx_items")
    @pool.disconnect
  end

  def test_isolation_level_is_applied_inside_the_block
    shown = @pool.transaction(isolation: :repeatable_read) { @pool.select("SHOW transaction_isolation").first.first }

    assert_equal "repeatable read", shown
  end

  def test_serializable_isolation_is_applied
    shown = @pool.transaction(isolation: :serializable) { @pool.select("SHOW transaction_isolation").first.first }

    assert_equal "serializable", shown
  end
end
