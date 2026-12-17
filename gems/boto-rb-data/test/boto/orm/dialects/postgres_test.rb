# frozen_string_literal: true

require "test_helper"
require "support/dialect_contract"

class PostgresDialectTest < Minitest::Test
  include DialectContract

  def mark = '"'

  def dialect
    Boto::Orm::Dialects::Postgres::INSTANCE
  end

  def test_name_and_returning
    assert_equal :postgres, dialect.name
    assert_predicate dialect, :returning?
  end

  def test_placeholder_is_numbered_across_the_limit
    assert_equal "$1", dialect.placeholder(1)
    assert_equal "$2", dialect.placeholder(2)
    assert_equal "$256", dialect.placeholder(256)
    assert_equal "$257", dialect.placeholder(257)
  end

  def test_placeholder_up_to_the_limit_is_the_prebuilt_frozen_string
    assert_same Boto::Orm::Dialects::Postgres::PLACEHOLDERS.first, dialect.placeholder(1)
    assert_predicate dialect.placeholder(257), :frozen?
  end

  def test_like_uses_like_with_escape
    assert_equal "order.name LIKE $1 ESCAPE '\\'", dialect.like("order.name", "$1")
  end

  def test_ilike_uses_ilike_with_escape
    assert_equal "order.name ILIKE $1 ESCAPE '\\'", dialect.ilike("order.name", "$1")
  end

  def test_isolation_sql_for_each_level
    assert_equal "SET TRANSACTION ISOLATION LEVEL READ COMMITTED", dialect.isolation_sql(:read_committed)
    assert_equal "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ", dialect.isolation_sql(:repeatable_read)
    assert_equal "SET TRANSACTION ISOLATION LEVEL SERIALIZABLE", dialect.isolation_sql(:serializable)
  end

  def test_transactions_begin_plain
    assert_equal "BEGIN", Boto::Orm::Dialects::Postgres::INSTANCE.begin_sql
  end
end
