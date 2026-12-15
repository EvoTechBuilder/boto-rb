# frozen_string_literal: true

require "test_helper"
require "sqlite3"

class SqliteStatementCacheTest < Minitest::Test
  def setup
    @database = SQLite3::Database.new(":memory:", results_as_hash: false)
    @cache = Boto::Orm::Adapters::Sqlite::StatementCache.new(@database)
  end

  def teardown
    @cache.close
    @database.close
  end

  def test_released_statement_is_taken_again_without_preparing
    statement = @cache.take("SELECT 1")
    @cache.release("SELECT 1", statement)

    assert_same statement, @cache.take("SELECT 1")
  end

  def test_same_sql_taken_twice_keeps_the_first_statement_cached
    first = @cache.take("SELECT 1")
    second = @cache.take("SELECT 1")
    @cache.release("SELECT 1", first)
    @cache.release("SELECT 1", second)

    refute_predicate first, :closed?
    assert_predicate second, :closed?
  end

  def test_statements_past_the_limit_are_closed_on_release
    limit = Boto::Orm::Adapters::Sqlite::StatementCache::LIMIT
    statements = Array.new(limit + 1) { |index| [index, @cache.take("SELECT #{index}")] }
    statements.each { |index, statement| @cache.release("SELECT #{index}", statement) }

    refute_predicate statements.first.last, :closed?
    assert_predicate statements.last.last, :closed?
  end
end
