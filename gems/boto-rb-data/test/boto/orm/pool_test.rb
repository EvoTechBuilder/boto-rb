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

  def test_connection_left_in_a_transaction_is_discarded
    adapter = @pool.with_connection do |connection|
      connection.execute("BEGIN")
      connection
    end

    refute_predicate adapter, :alive?
    assert_equal 0, @pool.stats[:in_use]
    refute_same adapter, @pool.with_connection { _1 }
  end

  def test_idle_connection_is_kept_for_the_next_checkout
    adapter = @pool.with_connection { _1 }

    assert_same adapter, @pool.with_connection { _1 }
  end
end

class PoolOptionsTest < Minitest::Test
  def test_prepared_statements_is_accepted_by_sqlite
    pool = Boto::Orm.connect("sqlite::memory:", prepared_statements: false)

    assert_equal [[1]], pool.select("SELECT 1")
  ensure
    pool&.disconnect
  end

  def test_prepared_statements_must_be_true_or_false
    error = assert_raises(ArgumentError) { Boto::Orm.connect("sqlite::memory:", prepared_statements: "yes") }

    assert_equal 'prepared_statements must be true or false, got "yes"', error.message
  end
end

class PostgresPreparedStatementsTest < Minitest::Test
  REPEATED_SQL = "SELECT 1"
  REPEATS = 3
  COUNT_SQL = "SELECT count(*) FROM pg_prepared_statements"
  COUNT_BY_TEXT_SQL = "SELECT count(*) FROM pg_prepared_statements WHERE statement = $1"
  PARAM_SQL = "SELECT $1::integer + 1"
  PID_SQL = "SELECT pg_backend_pid()"
  EXTRA_STATEMENTS = 20

  def test_disabled_pool_prepares_nothing
    assert_equal 0, prepared_after_repeats(prepared_statements: false)
  end

  def test_default_pool_prepares_repeated_statements
    assert_equal 1, prepared_after_repeats({})
  end

  # The server ends the idle session: libpq only learns it on the next query, which fails. The pool then
  # opens a new connection, whose cache starts empty, so no name from the dead session is ever executed.
  def test_a_connection_the_server_ended_starts_a_fresh_statement_cache
    pool = Boto::Orm.connect(postgres_url_or_skip, size: 1)
    REPEATS.times { pool.select(PARAM_SQL, [1]) }
    terminate(pool.select(PID_SQL).first.first)

    assert_raises(Boto::Orm::Error) { pool.select(PARAM_SQL, [1]) }
    REPEATS.times { assert_equal [[3]], pool.select(PARAM_SQL, [2]) }
    assert_equal 1, pool.select(COUNT_BY_TEXT_SQL, [PARAM_SQL]).first.first
  ensure
    pool&.disconnect
  end

  # More distinct statements than the limit: the server never holds more than STATEMENT_LIMIT for a connection.
  def test_distinct_statements_beyond_the_limit_stay_bounded_on_the_server
    pool = Boto::Orm.connect(postgres_url_or_skip, size: 1)
    limit = Boto::Orm::Adapters::Postgres::StatementCache::STATEMENT_LIMIT
    (limit + EXTRA_STATEMENTS).times { |index| 2.times { pool.select("SELECT #{index}") } }

    assert_equal limit, pool.select(COUNT_SQL).first.first
  ensure
    pool&.disconnect
  end

  private

  def terminate(pid)
    killer = Boto::Orm.connect(postgres_url_or_skip, size: 1, prepared_statements: false)
    killer.select("SELECT pg_terminate_backend($1)", [pid])
  ensure
    killer&.disconnect
  end

  # One connection only: the server statements of the pool are the ones this session holds.
  def prepared_after_repeats(options)
    pool = Boto::Orm.connect(postgres_url_or_skip, size: 1, **options)
    REPEATS.times { pool.select(REPEATED_SQL) }
    pool.select(COUNT_SQL).first.first
  ensure
    pool&.disconnect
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

class PostgresIdleTransactionTest < Minitest::Test
  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
  end

  def teardown
    @pool&.disconnect
  end

  def test_connection_left_in_a_transaction_is_discarded
    adapter = @pool.with_connection do |connection|
      connection.execute("BEGIN")
      connection
    end

    refute_predicate adapter, :alive?
    refute_same adapter, @pool.with_connection { _1 }
  end
end
