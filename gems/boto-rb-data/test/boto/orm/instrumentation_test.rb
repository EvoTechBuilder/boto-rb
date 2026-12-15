# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class InstrumentationTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @pool = Boto::Orm.connect("sqlite:#{File.join(@dir, 'app.sqlite3')}", size: 2)
    @pool.execute("CREATE TABLE measured (id INTEGER PRIMARY KEY)")
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@dir)
  end

  def test_subscriber_gets_the_sql_and_the_seconds
    seen = []
    @pool.instrument { |sql, seconds| seen << [sql, seconds] }

    @pool.select("SELECT id FROM measured")

    sql, seconds = seen.fetch(0)
    assert_equal "SELECT id FROM measured", sql
    assert_kind_of Float, seconds
    assert_operator seconds, :>=, 0
  end

  def test_transaction_commands_and_inserts_are_instrumented
    statements = []
    @pool.instrument { |sql, _seconds| statements << sql }

    @pool.transaction { @pool.insert("INSERT INTO measured (id) VALUES (?)", [1]) }

    assert_equal ["BEGIN IMMEDIATE", "INSERT INTO measured (id) VALUES (?)", "COMMIT"], statements
  end

  def test_unsubscribe_stops_the_calls
    calls = 0
    handle = @pool.instrument { calls += 1 }
    @pool.unsubscribe(handle)

    @pool.execute("SELECT 1")

    assert_equal 0, calls
  end

  def test_a_failed_statement_is_reported_too
    seen = []
    @pool.instrument { |sql, _seconds| seen << sql }

    assert_raises(Boto::Orm::Error) { @pool.execute("SELECT * FROM no_such_table") }

    assert_equal ["SELECT * FROM no_such_table"], seen
  end

  def test_subscriber_that_raises_does_not_break_the_query
    @pool.instrument { raise "broken subscriber" }

    assert_equal [[1]], @pool.select("SELECT 1")
  end

  def test_subscriber_that_raises_does_not_stop_the_others
    calls = 0
    @pool.instrument { raise "broken subscriber" }
    @pool.instrument { calls += 1 }

    @pool.execute("SELECT 1")

    assert_equal 1, calls
  end

  def test_instrument_returns_the_callable_as_handle
    handle = Boto::Orm::Instrumentation.new.subscribe(->(_sql, _seconds) {})

    assert_kind_of Proc, handle
  end
end
