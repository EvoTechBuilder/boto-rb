# frozen_string_literal: true

require "test_helper"

class QueryHookTest < Minitest::Test
  def setup
    @database = Sequel.sqlite
    @database.extend(Boto::Database::QueryHook::DatabaseExtension)
    @handles = []
    @calls = []
  end

  def teardown
    @handles.each { Boto::Database::QueryHook.unsubscribe(_1) }
    @database.disconnect
  end

  def test_subscriber_receives_the_sql_and_a_non_negative_duration
    subscribe_recorder

    @database.fetch("SELECT 1").all

    sql, seconds = @calls.find { _1.first == "SELECT 1" }
    assert_equal "SELECT 1", sql
    assert_operator seconds, :>=, 0
  end

  def test_without_subscribers_the_query_runs_untouched
    refute Boto::Database::QueryHook.subscribed?

    assert_equal [{ a: 1 }], @database.fetch("SELECT 1 AS a").all
    assert_empty @calls
  end

  def test_unsubscribe_stops_the_notifications
    handle = subscribe_recorder
    Boto::Database::QueryHook.unsubscribe(handle)
    @handles.delete(handle)

    @database.fetch("SELECT 1").all

    assert_empty @calls
    refute Boto::Database::QueryHook.subscribed?
  end

  def test_subscriber_error_does_not_break_the_query
    subscribe(->(_sql, _seconds) { raise "boom" })

    assert_equal [{ a: 1 }], @database.fetch("SELECT 1 AS a").all
  end

  def test_failing_query_notifies_and_the_error_still_propagates
    subscribe_recorder

    assert_raises(Sequel::DatabaseError) { @database.run("SELECT * FROM missing_table") }

    assert_equal ["SELECT * FROM missing_table"], @calls.map(&:first)
  end

  def test_every_subscriber_receives_the_query
    subscribe_recorder
    second = []
    subscribe(->(sql, seconds) { second << [sql, seconds] })

    @database.fetch("SELECT 1").all

    assert_includes @calls.map(&:first), "SELECT 1"
    assert_includes second.map(&:first), "SELECT 1"
  end

  def test_subscribe_rejects_something_that_is_not_callable
    assert_raises(ArgumentError) { Boto::Database::QueryHook.subscribe("not callable") }
  end

  private

  def subscribe(callable)
    handle = Boto::Database::QueryHook.subscribe(callable)
    @handles << handle
    handle
  end

  def subscribe_recorder
    subscribe(->(sql, seconds) { @calls << [sql, seconds] })
  end
end
