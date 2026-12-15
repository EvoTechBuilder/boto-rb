# frozen_string_literal: true

require "test_helper"

class SqlTest < Minitest::Test
  Sql = Boto::Telemetry::Instrumentation::Sql

  def test_replaces_strings_numbers_and_in_lists
    sql = "SELECT * FROM t WHERE a = 'x''y' AND b = -1.5e3 AND c IN (1, 2, 3)"

    assert_equal "SELECT * FROM t WHERE a = ? AND b = ? AND c IN (?)", Sql.normalize(sql)
  end

  def test_keeps_quoted_identifiers
    assert_equal 'SELECT "user" FROM "users" WHERE id = ?', Sql.normalize('SELECT "user" FROM "users" WHERE id = 7')
  end

  def test_keeps_backtick_identifiers_and_digits_inside_names
    assert_equal "SELECT `order`, t1.x2 FROM t1 WHERE y = ?", Sql.normalize("SELECT `order`, t1.x2 FROM t1 WHERE y = 9")
  end

  def test_keeps_booleans_and_null
    assert_equal "UPDATE t SET a = ?, b = TRUE, c = NULL, d = FALSE",
                 Sql.normalize("UPDATE t SET a = 1, b = TRUE, c = NULL, d = FALSE")
  end

  def test_collapses_whitespace_and_collapses_in_lists_of_strings
    sql = "SELECT *\n  FROM t\tWHERE k IN ( 'a' ,'b' )"

    assert_equal "SELECT * FROM t WHERE k IN (?)", Sql.normalize(sql)
  end

  def test_negative_numbers_with_exponents_are_replaced
    assert_equal "SELECT ?, ?", Sql.normalize("SELECT -2, 3E-4")
  end

  def test_truncates_long_statements_to_the_limit_with_ellipsis
    sql = "SELECT #{'a' * 3000}"
    normalized = Sql.normalize(sql)

    assert_equal Sql::MAX_LENGTH + Sql::ELLIPSIS.length, normalized.length
    assert normalized.end_with?(Sql::ELLIPSIS)
  end

  def test_statement_at_the_limit_is_not_truncated
    sql = "a" * Sql::MAX_LENGTH

    assert_equal sql, Sql.normalize(sql)
  end
end
