# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# The same behaviour on both databases: the pool does not know which one it serves.
module PoolContract
  def test_select_execute_and_insert_go_through_the_pool
    @pool.execute("CREATE TABLE pool_items (id INTEGER PRIMARY KEY, label TEXT)")
    @pool.execute("INSERT INTO pool_items (id, label) VALUES (1, 'a')")
    @pool.insert("INSERT INTO pool_items (id, label) VALUES (2, 'b')")

    assert_equal [[1, "a"], [2, "b"]], @pool.select("SELECT id, label FROM pool_items ORDER BY id")
  end

  def test_select_with_a_block_yields_each_row
    @pool.execute("CREATE TABLE pool_items (id INTEGER PRIMARY KEY)")
    @pool.execute("INSERT INTO pool_items (id) VALUES (7)")
    rows = []

    @pool.select("SELECT id FROM pool_items") { rows << it }

    assert_equal [[7]], rows
  end

  def test_stats_show_the_connection_in_use_only_inside_with_connection
    assert_equal 0, @pool.stats[:in_use]

    @pool.with_connection { assert_equal 1, @pool.stats[:in_use] }

    assert_equal 0, @pool.stats[:in_use]
  end

  def test_stats_report_the_configured_size
    assert_equal({ size: 2, in_use: 0, waiting: 0 }, @pool.stats)
  end

  def test_dead_connection_is_replaced_at_checkout
    first = @pool.with_connection { _1 }
    first.close

    assert_equal [[1]], @pool.select("SELECT 1")
    refute_same first, @pool.with_connection { _1 }
  end

  def test_disconnect_then_the_pool_refuses_work
    @pool.execute("SELECT 1")
    @pool.disconnect

    error = assert_raises(Boto::Orm::Error) { @pool.execute("SELECT 1") }

    assert_equal "pool is disconnected", error.message
  end

  def test_connection_returned_after_disconnect_is_closed
    adapter = @pool.with_connection { _1 }
    @pool.disconnect

    refute_predicate adapter, :alive?
  end
end

class SqlitePoolTest < Minitest::Test
  include PoolContract

  def setup
    @dir = Dir.mktmpdir
    @pool = Boto::Orm.connect("sqlite:#{File.join(@dir, 'pool.sqlite3')}", size: 2)
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@dir)
  end
end

class PostgresPoolTest < Minitest::Test
  include PoolContract

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    @pool.execute("DROP TABLE IF EXISTS pool_items")
  end

  # The test may have disconnected @pool already, so the cleanup goes through a pool of its own.
  def teardown
    @pool.disconnect
    cleanup = Boto::Orm.connect(postgres_url_or_skip, size: 1)
    cleanup.execute("DROP TABLE IF EXISTS pool_items")
    cleanup.disconnect
  end
end
