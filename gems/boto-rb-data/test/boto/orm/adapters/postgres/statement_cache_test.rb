# frozen_string_literal: true

require "test_helper"
require "pg"

class StatementCacheTest < Minitest::Test
  LIMIT = Boto::Orm::Adapters::Postgres::StatementCache::STATEMENT_LIMIT
  SQL = "SELECT 1"
  HITS = 100

  # Records what the cache asks of the connection; fail_exec! makes every exec raise.
  class FakeConnection
    attr_reader :prepared, :executed

    def initialize
      @prepared = []
      @executed = []
      @failing = false
    end

    def fail_exec!
      @failing = true
    end

    def prepare(name, sql)
      @prepared << [name, sql]
    end

    def exec(sql)
      raise PG::Error, "boom" if @failing

      @executed << sql
    end
  end

  def setup
    @connection = FakeConnection.new
    @cache = Boto::Orm::Adapters::Postgres::StatementCache.new(@connection)
  end

  def test_first_use_returns_nil_and_does_not_prepare
    assert_nil @cache.name_for(SQL)
    assert_empty @connection.prepared
  end

  def test_second_use_prepares_once_and_returns_the_name
    @cache.name_for(SQL)

    assert_equal "boto_1", @cache.name_for(SQL)
    assert_equal [["boto_1", SQL]], @connection.prepared
  end

  def test_third_use_returns_the_same_name_without_preparing_again
    2.times { @cache.name_for(SQL) }

    assert_equal "boto_1", @cache.name_for(SQL)
    assert_equal 1, @connection.prepared.size
  end

  def test_different_sql_gets_different_names
    2.times { @cache.name_for(SQL) }
    2.times { @cache.name_for("SELECT 2") }

    assert_equal %w[boto_1 boto_2], @connection.prepared.map(&:first)
  end

  def test_evicts_the_oldest_prepared_statement_and_restarts_its_count
    (LIMIT + 1).times { |index| 2.times { @cache.name_for("SELECT #{index}") } }

    assert_equal "DEALLOCATE boto_1", @connection.executed.first
    assert_nil @cache.name_for("SELECT 0")
  end

  def test_recently_used_statement_is_not_evicted
    2.times { @cache.name_for("SELECT 0") }
    (LIMIT - 1).times { |index| 2.times { @cache.name_for("SELECT #{index + 1}") } }
    @cache.name_for("SELECT 0")
    2.times { @cache.name_for("SELECT extra") }

    assert_equal "DEALLOCATE boto_2", @connection.executed.first
    assert_equal "boto_1", @cache.name_for("SELECT 0")
  end

  def test_seen_once_list_is_bounded
    (LIMIT + 1).times { |index| @cache.name_for("SELECT #{index}") }

    assert_nil @cache.name_for("SELECT 0")
    assert_empty @connection.prepared
  end

  def test_forget_deallocates_a_prepared_statement
    2.times { @cache.name_for(SQL) }
    @cache.forget(SQL)

    assert_equal ["DEALLOCATE boto_1"], @connection.executed
    assert_nil @cache.name_for(SQL)
  end

  def test_forget_of_an_unknown_sql_sends_nothing
    assert_nil @cache.forget(SQL)
    assert_empty @connection.executed
  end

  def test_forget_does_not_raise_when_deallocate_fails
    2.times { @cache.name_for(SQL) }
    @connection.fail_exec!

    assert_nil @cache.forget(SQL)
  end

  def test_cache_hit_does_not_allocate
    2.times { @cache.name_for(SQL) }

    assert_operator allocations_during { HITS.times { @cache.name_for(SQL) } }, :<, 10
  end
end
