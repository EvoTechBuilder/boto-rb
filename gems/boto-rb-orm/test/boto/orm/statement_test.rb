# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# The same checks on both databases: a Statement only calls the pool, so its SQL is the same everywhere.
module StatementContract
  WARMUP_ROUNDS = 3
  ROUNDS = 100

  def setup_statement_table
    @pool.execute("DROP TABLE IF EXISTS statement_items")
    @pool.execute("CREATE TABLE statement_items (id INTEGER PRIMARY KEY, label TEXT)")
    @pool.execute("INSERT INTO statement_items (id, label) VALUES (1, 'a'), (2, 'b'), (3, 'c')")
  end

  def placeholder
    @pool.dialect.placeholder(1)
  end

  def test_select_returns_the_rows_as_arrays
    statement = select_statement

    assert_equal [[2, "b"], [3, "c"]], statement.call(@pool, [1])
  end

  def test_each_yields_the_rows_without_an_array_of_rows
    rows = []

    assert_nil select_statement.each(@pool, [1]) { rows << _1 }
    assert_equal [[2, "b"], [3, "c"]], rows
  end

  def test_each_refuses_a_statement_that_is_not_a_select
    statement = Boto::Orm::Statement.new(sql: "DELETE FROM statement_items", arity: 0, kind: :execute)

    assert_raises(ArgumentError) { statement.each(@pool, []) { nil } }
  end

  def test_execute_returns_the_affected_rows
    statement = Boto::Orm::Statement.new(sql: "UPDATE statement_items SET label = 'z' WHERE id > #{placeholder}",
                                         arity: 1, kind: :execute)

    assert_equal 2, statement.call(@pool, [1])
  end

  def test_insert_returns_the_id
    returning = @pool.dialect.returning? ? " RETURNING id" : ""
    statement = Boto::Orm::Statement.new(sql: "INSERT INTO statement_items (id, label) VALUES (4, #{placeholder})#{returning}",
                                         arity: 1, kind: :insert)

    assert_equal 4, statement.call(@pool, ["d"])
    assert_equal [[4, "d"]], @pool.select("SELECT id, label FROM statement_items WHERE label = 'd'")
  end

  def test_wrong_number_of_binds_raises_before_the_database
    error = assert_raises(ArgumentError) { select_statement.call(@pool, []) }

    assert_equal "statement takes 1 binds, got 0", error.message
  end

  def test_statement_is_frozen_with_its_sql_and_decoders_frozen
    statement = Boto::Orm::Statement.new(sql: +"SELECT 1", arity: 0, kind: :select, decoders: [nil].dup)

    assert_predicate statement, :frozen?
    assert_predicate statement.sql, :frozen?
    assert_predicate statement.decoders, :frozen?
  end

  def test_call_allocates_what_the_pool_allocates
    statement = select_statement
    sql = select_sql
    binds = [1]
    direct = measure_allocations { @pool.select(sql, binds, decoders: nil) }
    through_statement = measure_allocations { statement.call(@pool, binds) }

    assert_equal direct, through_statement
  end

  private

  def select_sql
    "SELECT id, label FROM statement_items WHERE id > #{placeholder} ORDER BY id"
  end

  def select_statement
    Boto::Orm::Statement.new(sql: select_sql, arity: 1, kind: :select)
  end

  # The warm-up runs inside the same measuring block, so the measured round is not the first one of its kind.
  def measure_allocations
    total = nil
    (WARMUP_ROUNDS + 1).times { total = allocations_during { ROUNDS.times { yield } } }
    total
  end
end

class SqliteStatementTest < Minitest::Test
  include StatementContract

  def setup
    @dir = Dir.mktmpdir
    @pool = Boto::Orm.connect("sqlite:#{File.join(@dir, 'statement.sqlite3')}", size: 2)
    setup_statement_table
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@dir)
  end
end

class PostgresStatementTest < Minitest::Test
  include StatementContract

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    setup_statement_table
  end

  def teardown
    @pool.execute("DROP TABLE IF EXISTS statement_items")
    @pool.disconnect
  end
end
