# frozen_string_literal: true

require "test_helper"

# Each case compiles the same builder for SQLite (`?`) and PostgreSQL (`$n`); the expected SQL is written with `?`.
class QueryToSqlTest < Minitest::Test
  SQLITE = Boto::Orm::Dialects::Sqlite::INSTANCE
  POSTGRES = Boto::Orm::Dialects::Postgres::INSTANCE
  ESCAPE_SQL = "ESCAPE '\\'"

  def test_where_hash_with_scalar_nil_and_array
    assert_compiles('SELECT * FROM "orders" WHERE "a" = ? AND "b" IS NULL AND "c" IN (?, ?)', [1, 2, 3]) do |query|
      query.where(a: 1, b: nil, c: [2, 3])
    end
  end

  def test_empty_array_is_always_false
    assert_compiles('SELECT * FROM "orders" WHERE (1 = 0)', []) { _1.where(c: []) }
  end

  def test_inclusive_range_is_between
    assert_compiles('SELECT * FROM "orders" WHERE "n" BETWEEN ? AND ?', [1, 5]) { _1.where(n: 1..5) }
  end

  def test_exclusive_range_is_lower_bound_and_strict_upper_bound
    assert_compiles('SELECT * FROM "orders" WHERE ("n" >= ? AND "n" < ?)', [1, 5]) { _1.where(n: 1...5) }
  end

  def test_range_without_end_is_lower_bound_only
    assert_compiles('SELECT * FROM "orders" WHERE "n" >= ?', [1]) { _1.where(n: 1..) }
  end

  def test_range_without_start_is_upper_bound_only
    assert_compiles('SELECT * FROM "orders" WHERE "n" <= ?', [5]) { _1.where(n: ..5) }
    assert_compiles('SELECT * FROM "orders" WHERE "n" < ?', [5]) { _1.where(n: ...5) }
  end

  def test_or_and_not_combine_with_parentheses
    assert_compiles('SELECT * FROM "orders" WHERE ("a" = ? OR "b" = ?)', [1, 2]) do |query|
      query.where((query[:a] == 1) | (query[:b] == 2))
    end
    assert_compiles('SELECT * FROM "orders" WHERE ("a" > ? AND "b" < ?)', [1, 2]) do |query|
      query.where((query[:a] > 1) & (query[:b] < 2))
    end
    assert_compiles('SELECT * FROM "orders" WHERE NOT ("a" = ?)', [1]) { _1.where(!(_1[:a] == 1)) }
  end

  def test_nested_expressions_keep_precedence
    assert_compiles('SELECT * FROM "orders" WHERE ("a" = ? AND (NOT ("b" = ?) OR "c" IS NULL))', [1, 2]) do |query|
      query.where((query[:a] == 1) & (!(query[:b] == 2) | query[:c].null))
    end
  end

  def test_column_against_column_has_no_bind
    assert_compiles('SELECT * FROM "orders" WHERE "a" = "b"', []) { _1.where(_1[:a] == _1[:b]) }
  end

  def test_comparison_operators_bind_the_value
    assert_compiles('SELECT * FROM "orders" WHERE "a" <> ?', [1]) { _1.where(_1[:a] != 1) }
    assert_compiles('SELECT * FROM "orders" WHERE "a" <= ?', [1]) { _1.where(_1[:a] <= 1) }
    assert_compiles('SELECT * FROM "orders" WHERE "a" >= ?', [1]) { _1.where(_1[:a] >= 1) }
  end

  def test_nil_comparisons_become_null_checks
    assert_compiles('SELECT * FROM "orders" WHERE "a" IS NULL', []) { _1.where(_1[:a] == nil) }
    assert_compiles('SELECT * FROM "orders" WHERE "a" IS NOT NULL', []) { _1.where(_1[:a] != nil) }
    assert_compiles('SELECT * FROM "orders" WHERE "a" IS NOT NULL', []) { _1.where(_1[:a].not_null) }
  end

  def test_in_takes_a_list
    assert_compiles('SELECT * FROM "orders" WHERE "a" IN (?, ?)', [1, 2]) { _1.where(_1[:a].in([1, 2])) }
  end

  def test_like_keeps_the_user_pattern
    assert_compiles("SELECT * FROM \"orders\" WHERE \"title\" LIKE ? #{ESCAPE_SQL}", ["a%b"],
                    postgres_sql: "SELECT * FROM \"orders\" WHERE \"title\" LIKE $1 #{ESCAPE_SQL}") do |query|
      query.where(query[:title].like("a%b"))
    end
  end

  def test_ilike_is_case_insensitive_only_on_postgres
    assert_compiles("SELECT * FROM \"orders\" WHERE \"title\" LIKE ? #{ESCAPE_SQL}", ["a%b"],
                    postgres_sql: "SELECT * FROM \"orders\" WHERE \"title\" ILIKE $1 #{ESCAPE_SQL}") do |query|
      query.where(query[:title].ilike("a%b"))
    end
  end

  def test_contains_escapes_wildcards_and_backslash
    assert_compiles("SELECT * FROM \"orders\" WHERE \"title\" LIKE ? #{ESCAPE_SQL}", ["%50\\%\\_\\\\%"],
                    postgres_sql: "SELECT * FROM \"orders\" WHERE \"title\" ILIKE $1 #{ESCAPE_SQL}") do |query|
      query.where(query[:title].contains("50%_\\"))
    end
  end

  def test_starts_with_escapes_underscore_and_appends_wildcard
    assert_compiles("SELECT * FROM \"orders\" WHERE \"title\" LIKE ? #{ESCAPE_SQL}", ["a\\_b%"],
                    postgres_sql: "SELECT * FROM \"orders\" WHERE \"title\" ILIKE $1 #{ESCAPE_SQL}") do |query|
      query.where(query[:title].starts_with("a_b"))
    end
  end

  def test_raw_fragment_takes_binds_in_order
    assert_compiles('SELECT * FROM "orders" WHERE (lower(title) = ?)', ["x"]) do |query|
      query.where(query.sql("lower(title) = ?", "x"))
    end
  end

  def test_order_mixes_asc_and_desc
    assert_compiles('SELECT * FROM "orders" ORDER BY "a" ASC, "b" DESC', []) do |query|
      query.order(:a, query[:b].desc)
    end
  end

  def test_limit_and_offset_are_binds
    assert_compiles('SELECT * FROM "orders" LIMIT ? OFFSET ?', [10, 20]) { _1.limit(10).offset(20) }
  end

  def test_select_replaces_the_star_with_quoted_columns
    assert_compiles('SELECT "id", "title" FROM "orders" WHERE "a" = ?', [1]) do |query|
      query.select(:id, :title).where(a: 1)
    end
  end

  def test_count_ignores_order_limit_and_offset
    assert_compiles('SELECT COUNT(*) FROM "orders" WHERE "a" = ?', [1], final: :count_sql) do |query|
      query.where(a: 1).order(:a).limit(2).offset(3)
    end
  end

  def test_exists_selects_one_row
    assert_compiles('SELECT 1 FROM "orders" WHERE "a" = ? LIMIT 1', [1], final: :exists_sql) { _1.where(a: 1) }
  end

  def test_delete_with_where
    assert_compiles('DELETE FROM "orders" WHERE "a" = ?', [1], final: :delete_sql) { _1.where(a: 1) }
  end

  def test_identifier_quote_doubles_the_double_quote
    query = Boto::Orm::Query.new(table: :'we"ird', dialect: SQLITE)

    assert_equal ['SELECT * FROM "we""ird"', []], query.to_sql
  end

  private

  # Runs the same builder on both dialects and checks the SQL and the binds of the final method.
  def assert_compiles(sql, binds, final: :to_sql, postgres_sql: numbered(sql))
    assert_equal [sql, binds], yield(build(SQLITE)).public_send(final)
    assert_equal [postgres_sql, binds], yield(build(POSTGRES)).public_send(final)
  end

  def build(dialect)
    Boto::Orm::Query.new(table: :orders, dialect: dialect)
  end

  def numbered(sql)
    index = 0
    sql.gsub("?") { "$#{index += 1}" }
  end
end
