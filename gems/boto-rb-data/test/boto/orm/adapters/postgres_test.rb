# frozen_string_literal: true

require "test_helper"
require "support/adapter_contract"

class PostgresAdapterTest < Minitest::Test
  include AdapterContract

  COLUMN_ROWS = 100
  COLUMN_CEILING = 20
  CALLS = 50
  # The find is measured over more calls: the LRU's hash rebuilds now and then, one object per thousand calls.
  FIND_CALLS = 1000
  FIND_TOLERANCE = 0.01

  def open_adapter
    Boto::Orm::Adapters::Postgres.connect(url: postgres_url_or_skip)
  end

  def schema_statements
    [
      "CREATE TABLE contract_parents (id INTEGER PRIMARY KEY)",
      "CREATE TABLE contract_items (id SERIAL PRIMARY KEY, label TEXT NOT NULL, code TEXT UNIQUE, " \
      "quantity INTEGER, active BOOLEAN, amount NUMERIC(10,2), issued_on DATE, happened_at TIMESTAMP, payload JSON, " \
      "parent_id INTEGER REFERENCES contract_parents(id))"
    ]
  end

  def test_timestamp_is_read_as_utc_whatever_the_session_zone
    @adapter.execute("SET TIME ZONE 'America/Sao_Paulo'")
    time = Time.utc(2024, 1, 2, 3, 4, 5, 123_456)

    assert_equal time, round_trip("happened_at", :time, time)
  end

  def test_void_result_reads_as_nil_without_a_warning
    rows = nil

    assert_silent { rows = @adapter.select("SELECT pg_sleep(0)") }
    assert_equal [[nil]], rows
  end

  def test_timestamp_with_a_write_zone_reads_and_writes_the_zone_clock
    zoned = Boto::Orm::Adapters::Postgres.connect(url: postgres_url_or_skip, time_zone: "-03:00")
    time = Time.utc(2024, 1, 2, 3, 4, 5, 123_456)
    id = zoned.insert("INSERT INTO contract_items (label, happened_at) VALUES ($1, $2) RETURNING id", ["z", time])

    # The UTC adapter reads the stored clock as UTC: 00:04 is 03:04 UTC written as the -03:00 clock.
    assert_equal [[Time.utc(2024, 1, 2, 0, 4, 5, 123_456)]],
                 @adapter.select("SELECT happened_at FROM contract_items WHERE id = $1", [id])
    assert_equal [[time]], zoned.select("SELECT happened_at FROM contract_items WHERE id = $1", [id])
  ensure
    zoned&.close
  end

  # The driver builds the column itself: no Array per row, so a hundred rows cost about what one does.
  def test_select_column_allocates_no_array_per_row
    @adapter.execute("INSERT INTO contract_items (label) SELECT 'x' FROM generate_series(1, #{COLUMN_ROWS})")
    sql = "SELECT id FROM contract_items"

    assert_equal COLUMN_ROWS, @adapter.select_column(sql).size
    assert_operator allocations { @adapter.select_column(sql) }, :<=, COLUMN_CEILING
  end

  def test_hash_and_array_binds_are_sent_as_json_text
    id = @adapter.insert("INSERT INTO contract_items (label, payload) VALUES ($1, $2) RETURNING id",
                         ["a", { "k" => [1] }])

    assert_equal [[{ "k" => [1] }]], @adapter.select("SELECT payload FROM contract_items WHERE id = $1", [id])
  end

  def test_repeated_sql_is_prepared_from_its_second_run
    sql = "SELECT label FROM contract_items WHERE id = $1"
    id = insert_item

    2.times { @adapter.select(sql, [id]) }

    assert_equal [[1]], @adapter.select("SELECT count(*) FROM pg_prepared_statements WHERE statement = $1", [sql])
  end

  def test_statement_cache_off_leaves_no_server_statement
    adapter = Boto::Orm::Adapters::Postgres.connect(url: postgres_url_or_skip, prepared_statements: false)
    3.times { adapter.select("SELECT 1") }

    assert_equal [[0]], adapter.select("SELECT count(*) FROM pg_prepared_statements")
  ensure
    adapter&.close
  end

  def test_prepared_statement_follows_an_alter_outside_a_transaction
    sql = "SELECT * FROM contract_items WHERE id = $1"
    id = insert_item
    3.times { @adapter.select(sql, [id]) }
    width = @adapter.select(sql, [id]).first.size

    @adapter.execute("ALTER TABLE contract_items ADD COLUMN extra INTEGER")

    assert_equal width + 1, @adapter.select(sql, [id]).first.size
  end

  def test_prepared_statement_after_an_alter_inside_a_transaction_raises_then_recovers
    sql = "SELECT * FROM contract_items WHERE id = $1"
    id = insert_item
    3.times { @adapter.select(sql, [id]) }
    width = @adapter.select(sql, [id]).first.size
    @adapter.execute("ALTER TABLE contract_items ADD COLUMN extra INTEGER")
    @adapter.execute("BEGIN")

    assert_raises(Boto::Orm::Error) { @adapter.select(sql, [id]) }
    @adapter.execute("ROLLBACK")

    assert_equal width + 1, @adapter.select(sql, [id]).first.size
  end

  # The cached statement skips the parse, so a find allocates no more than the plain path.
  def test_find_allocates_no_more_with_the_statement_cache
    id = insert_item
    sql = "SELECT id, label FROM contract_items WHERE id = $1"
    plain = Boto::Orm::Adapters::Postgres.connect(url: postgres_url_or_skip, prepared_statements: false)
    cached_allocations = allocations(calls: FIND_CALLS) { @adapter.select(sql, [id]) }
    plain_allocations = allocations(calls: FIND_CALLS) { plain.select(sql, [id]) }

    assert_operator cached_allocations, :<=, plain_allocations + FIND_TOLERANCE
  ensure
    plain&.close
  end

  private

  def allocations(calls: CALLS, &)
    3.times(&)
    before = GC.stat(:total_allocated_objects)
    calls.times(&)
    (GC.stat(:total_allocated_objects) - before).fdiv(calls)
  end
end

# No server needed: the port is closed on purpose, so this runs without BOTO_TEST_POSTGRES_URL.
class PostgresConnectionTest < Minitest::Test
  def test_connection_failure_does_not_carry_the_password
    error = assert_raises(Boto::Orm::ConnectionError) do
      Boto::Orm::Adapters::Postgres.connect(host: "127.0.0.1", port: 1, dbname: "boto", password: "secret-pass-xyz")
    end

    refute_includes error.message, "secret-pass-xyz"
    assert_nil error.cause
  end
end
