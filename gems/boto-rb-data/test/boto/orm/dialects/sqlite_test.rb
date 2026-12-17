# frozen_string_literal: true

require "test_helper"
require "support/dialect_contract"

class SqliteDialectTest < Minitest::Test
  include DialectContract

  def mark = "`"

  def dialect
    Boto::Orm::Dialects::Sqlite::INSTANCE
  end

  def test_name_and_returning
    assert_equal :sqlite, dialect.name
    refute_predicate dialect, :returning?
  end

  def test_placeholder_is_always_a_question_mark
    [1, 2, 256, 257].each { assert_equal "?", dialect.placeholder(it) }
  end

  def test_like_and_ilike_share_the_same_expression
    expected = "order.name LIKE ? ESCAPE '\\'"

    assert_equal expected, dialect.like("order.name", "?")
    assert_equal expected, dialect.ilike("order.name", "?")
  end

  def test_every_isolation_level_is_nil
    %i[read_committed repeatable_read serializable].each { assert_nil dialect.isolation_sql(it) }
  end

  def test_transactions_begin_immediate
    assert_equal "BEGIN IMMEDIATE", Boto::Orm::Dialects::Sqlite::INSTANCE.begin_sql
  end
end
