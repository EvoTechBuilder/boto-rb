# frozen_string_literal: true

require "test_helper"

class QueryHookTest < Minitest::Test
  def setup
    @pool = Boto::Orm.connect("sqlite::memory:")
    @handles = []
    @calls = []
  end

  def teardown
    @handles.each { Boto::Database::QueryHook.unsubscribe(it) }
    Boto::Database::QueryHook.unwatch(@pool)
    @pool.disconnect
  end

  def test_subscriber_receives_the_sql_and_a_non_negative_duration
    watch_pool
    subscribe_recorder

    @pool.select("SELECT 1")

    sql, seconds = @calls.find { it.first == "SELECT 1" }
    assert_equal "SELECT 1", sql
    assert_operator seconds, :>=, 0
  end

  def test_without_subscribers_the_pool_is_not_instrumented
    watch_pool

    assert_equal [[1]], @pool.select("SELECT 1")
    assert_empty @calls
  end

  def test_a_pool_watched_after_the_subscription_is_timed_too
    subscribe_recorder
    watch_pool

    @pool.select("SELECT 2")

    assert_equal ["SELECT 2"], @calls.map(&:first)
  end

  def test_unsubscribe_stops_the_notifications
    watch_pool
    handle = subscribe_recorder
    Boto::Database::QueryHook.unsubscribe(handle)
    @handles.delete(handle)

    @pool.select("SELECT 1")

    assert_empty @calls
    refute_predicate Boto::Database::QueryHook, :subscribed?
  end

  def test_unwatched_pool_stops_the_notifications
    watch_pool
    subscribe_recorder
    Boto::Database::QueryHook.unwatch(@pool)

    @pool.select("SELECT 1")

    assert_empty @calls
  end

  def test_subscriber_error_does_not_break_the_query
    watch_pool
    subscribe(->(_sql, _seconds) { raise "boom" })

    assert_equal [[1]], @pool.select("SELECT 1")
  end

  # The Orm instruments only the statements that succeed, so a failing one is not notified (a known gap of the Orm).
  def test_failing_query_still_raises_for_the_caller
    watch_pool
    subscribe_recorder

    assert_raises(Boto::Orm::Error) { @pool.execute("SELECT * FROM missing_table") }
  end

  def test_every_subscriber_receives_the_query
    watch_pool
    subscribe_recorder
    second = []
    subscribe(->(sql, seconds) { second << [sql, seconds] })

    @pool.select("SELECT 1")

    assert_includes @calls.map(&:first), "SELECT 1"
    assert_includes second.map(&:first), "SELECT 1"
  end

  def test_subscribe_rejects_something_that_is_not_callable
    assert_raises(ArgumentError) { Boto::Database::QueryHook.subscribe("not callable") }
  end

  private

  def watch_pool
    Boto::Database::QueryHook.watch(@pool)
  end

  def subscribe(callable)
    handle = Boto::Database::QueryHook.subscribe(callable)
    @handles << handle
    handle
  end

  def subscribe_recorder
    subscribe(->(sql, seconds) { @calls << [sql, seconds] })
  end
end
