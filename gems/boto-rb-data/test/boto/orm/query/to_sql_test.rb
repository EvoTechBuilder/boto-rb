# frozen_string_literal: true

require "test_helper"

# Each case compiles the same builder for SQLite (`?`) and PostgreSQL (`$n`); the expected SQL is written with `?`.
class QueryToSqlTest < Minitest::Test
  SQLITE = Boto::Orm::Dialects::Sqlite::INSTANCE
  POSTGRES = Boto::Orm::Dialects::Postgres::INSTANCE
  ESCAPE_SQL = "ESCAPE '\\'"

  def test_where_hash_with_scalar_nil_and_array
    assert_compiles("SELECT * FROM `orders` WHERE `a` = ? AND `b` IS NULL AND `c` IN (?, ?)", [1, 2, 3]) do |query|
      query.where(a: 1, b: nil, c: [2, 3])
    end
  end

  def test_empty_array_is_always_false
    assert_compiles("SELECT * FROM `orders` WHERE (1 = 0)", []) { it.where(c: []) }
  end

  def test_inclusive_range_is_between
    assert_compiles("SELECT * FROM `orders` WHERE `n` BETWEEN ? AND ?", [1, 5]) { it.where(n: 1..5) }
  end

  def test_exclusive_range_is_lower_bound_and_strict_upper_bound
    assert_compiles("SELECT * FROM `orders` WHERE (`n` >= ? AND `n` < ?)", [1, 5]) { it.where(n: 1...5) }
  end

  def test_range_without_end_is_lower_bound_only
    assert_compiles("SELECT * FROM `orders` WHERE `n` >= ?", [1]) { it.where(n: 1..) }
  end

  def test_range_without_start_is_upper_bound_only
    assert_compiles("SELECT * FROM `orders` WHERE `n` <= ?", [5]) { it.where(n: ..5) }
    assert_compiles("SELECT * FROM `orders` WHERE `n` < ?", [5]) { it.where(n: ...5) }
  end

  def test_or_and_not_combine_with_parentheses
    assert_compiles("SELECT * FROM `orders` WHERE (`a` = ? OR `b` = ?)", [1, 2]) do |query|
      query.where((query[:a] == 1) | (query[:b] == 2))
    end
    assert_compiles("SELECT * FROM `orders` WHERE (`a` > ? AND `b` < ?)", [1, 2]) do |query|
      query.where((query[:a] > 1) & (query[:b] < 2))
    end
    assert_compiles("SELECT * FROM `orders` WHERE NOT (`a` = ?)", [1]) { it.where(!(it[:a] == 1)) }
  end

  def test_nested_expressions_keep_precedence
    assert_compiles("SELECT * FROM `orders` WHERE (`a` = ? AND (NOT (`b` = ?) OR `c` IS NULL))", [1, 2]) do |query|
      query.where((query[:a] == 1) & (!(query[:b] == 2) | query[:c].null))
    end
  end

  def test_column_against_column_has_no_bind
    assert_compiles("SELECT * FROM `orders` WHERE `a` = `b`", []) { it.where(it[:a] == it[:b]) }
  end

  def test_comparison_operators_bind_the_value
    assert_compiles("SELECT * FROM `orders` WHERE `a` <> ?", [1]) { it.where(it[:a] != 1) }
    assert_compiles("SELECT * FROM `orders` WHERE `a` <= ?", [1]) { it.where(it[:a] <= 1) }
    assert_compiles("SELECT * FROM `orders` WHERE `a` >= ?", [1]) { it.where(it[:a] >= 1) }
  end

  def test_nil_comparisons_become_null_checks
    assert_compiles("SELECT * FROM `orders` WHERE `a` IS NULL", []) { _1.where(_1[:a] == nil) }
    assert_compiles("SELECT * FROM `orders` WHERE `a` IS NOT NULL", []) { _1.where(_1[:a] != nil) }
    assert_compiles("SELECT * FROM `orders` WHERE `a` IS NOT NULL", []) { it.where(it[:a].not_null) }
  end

  def test_in_takes_a_list
    assert_compiles("SELECT * FROM `orders` WHERE `a` IN (?, ?)", [1, 2]) { it.where(it[:a].in([1, 2])) }
  end

  def test_like_keeps_the_user_pattern
    assert_compiles("SELECT * FROM `orders` WHERE `title` LIKE ? #{ESCAPE_SQL}", ["a%b"],
                    postgres_sql: "SELECT * FROM \"orders\" WHERE \"title\" LIKE $1 #{ESCAPE_SQL}") do |query|
      query.where(query[:title].like("a%b"))
    end
  end

  def test_ilike_is_case_insensitive_only_on_postgres
    assert_compiles("SELECT * FROM `orders` WHERE `title` LIKE ? #{ESCAPE_SQL}", ["a%b"],
                    postgres_sql: "SELECT * FROM \"orders\" WHERE \"title\" ILIKE $1 #{ESCAPE_SQL}") do |query|
      query.where(query[:title].ilike("a%b"))
    end
  end

  def test_contains_escapes_wildcards_and_backslash
    assert_compiles("SELECT * FROM `orders` WHERE `title` LIKE ? #{ESCAPE_SQL}", ["%50\\%\\_\\\\%"],
                    postgres_sql: "SELECT * FROM \"orders\" WHERE \"title\" ILIKE $1 #{ESCAPE_SQL}") do |query|
      query.where(query[:title].contains("50%_\\"))
    end
  end

  def test_starts_with_escapes_underscore_and_appends_wildcard
    assert_compiles("SELECT * FROM `orders` WHERE `title` LIKE ? #{ESCAPE_SQL}", ["a\\_b%"],
                    postgres_sql: "SELECT * FROM \"orders\" WHERE \"title\" ILIKE $1 #{ESCAPE_SQL}") do |query|
      query.where(query[:title].starts_with("a_b"))
    end
  end

  def test_raw_fragment_takes_binds_in_order
    assert_compiles("SELECT * FROM `orders` WHERE (lower(title) = ?)", ["x"]) do |query|
      query.where(query.sql("lower(title) = ?", "x"))
    end
  end

  def test_order_mixes_asc_and_desc
    assert_compiles("SELECT * FROM `orders` ORDER BY `a` ASC, `b` DESC", []) do |query|
      query.order(:a, query[:b].desc)
    end
  end

  def test_limit_and_offset_are_binds
    assert_compiles("SELECT * FROM `orders` LIMIT ? OFFSET ?", [10, 20]) { it.limit(10).offset(20) }
  end

  def test_select_replaces_the_star_with_quoted_columns
    assert_compiles("SELECT `id`, `title` FROM `orders` WHERE `a` = ?", [1]) do |query|
      query.select(:id, :title).where(a: 1)
    end
  end

  def test_count_ignores_order_limit_and_offset
    assert_compiles("SELECT COUNT(*) FROM `orders` WHERE `a` = ?", [1], final: :count_sql) do |query|
      query.where(a: 1).order(:a).limit(2).offset(3)
    end
  end

  def test_exists_selects_one_row
    assert_compiles("SELECT 1 FROM `orders` WHERE `a` = ? LIMIT 1", [1], final: :exists_sql) { it.where(a: 1) }
  end

  def test_delete_with_where
    assert_compiles("DELETE FROM `orders` WHERE `a` = ?", [1], final: :delete_sql) { it.where(a: 1) }
  end

  def test_update_writes_the_values_before_the_where
    assert_update("UPDATE `orders` SET `a` = ?, `b` = ? WHERE `c` = ?", [1, nil, 3]) do |query|
      query.where(c: 3).update_sql(a: 1, b: nil)
    end
  end

  def test_update_with_increment_and_decrement_refers_to_the_column
    assert_update("UPDATE `orders` SET `a` = `a` + ?, `b` = `b` - ? WHERE `c` = ?", [1, 2, 3]) do |query|
      query.where(c: 3).update_sql(a: query[:a] + 1, b: query[:b] - 2)
    end
  end

  def test_update_with_a_conditional_where
    assert_update("UPDATE `orders` SET `a` = ? WHERE (`id` = ? AND `used_at` IS NULL)", [1, 7]) do |query|
      query.where((query[:id] == 7) & query[:used_at].null).update_sql(a: 1)
    end
  end

  def test_update_refuses_without_a_where_and_with_no_values
    assert_raises(ArgumentError) { build(SQLITE).update_sql(a: 1) }
    assert_raises(ArgumentError) { build(SQLITE).where(a: 1).update_sql({}) }
  end

  def test_increment_only_works_as_the_value_of_an_update
    assert_raises(ArgumentError) { build(SQLITE)[:a] + "x" }
    assert_raises(ArgumentError) { build(SQLITE).where(build(SQLITE)[:a] + 1) }
    assert_raises(ArgumentError) { build(SQLITE).where(a: build(SQLITE)[:a] + 1).to_sql }
  end

  def test_identifier_quote_doubles_the_double_quote
    query = Boto::Orm::Query.new(table: :'we"ird', dialect: POSTGRES)

    assert_equal ['SELECT * FROM "we""ird"', []], query.to_sql
  end

  def test_sqlite_quote_doubles_the_backtick
    query = Boto::Orm::Query.new(table: :"we`ird", dialect: SQLITE)

    assert_equal ["SELECT * FROM `we``ird`", []], query.to_sql
  end

  def test_distinct_adds_distinct_to_the_select
    assert_compiles("SELECT DISTINCT `n` FROM `orders` WHERE `a` = ?", [1]) do |query|
      query.select(:n).where(a: 1).distinct
    end
  end

  def test_distinct_count_counts_the_distinct_rows_in_a_subquery
    assert_compiles("SELECT COUNT(*) FROM (SELECT DISTINCT * FROM `orders` WHERE `a` = ?) boto_distinct", [1],
                    final: :count_sql) do |query|
      query.where(a: 1).distinct
    end
  end

  def test_distinct_count_of_a_selected_column_keeps_its_columns
    assert_compiles("SELECT COUNT(*) FROM (SELECT DISTINCT `n` FROM `orders`) boto_distinct", [],
                    final: :count_sql) { it.select(:n).distinct }
  end

  def test_aggregate_keeps_only_the_where_and_ignores_order_and_limit
    assert_aggregate("SELECT SUM(`total`) FROM `orders` WHERE `a` = ?", [1], :sum, :total) do |query|
      query.where(a: 1).order(:id).limit(5).offset(2)
    end
  end

  def test_distinct_goes_inside_the_aggregate_call
    assert_aggregate("SELECT AVG(DISTINCT `total`) FROM `orders`", [], :average, :total, &:distinct)
    assert_aggregate("SELECT COUNT(`note`) FROM `orders`", [], :count, :note, &:itself)
    assert_aggregate("SELECT COUNT(DISTINCT `note`) FROM `orders`", [], :count, :note, &:distinct)
  end

  private

  # Runs the same builder on both dialects and checks the SQL and the binds of the aggregate.
  def assert_aggregate(sql, binds, function, column)
    assert_equal [sql, binds], yield(build(SQLITE)).aggregate_sql(function, column)
    assert_equal [numbered(sql), binds], yield(build(POSTGRES)).aggregate_sql(function, column)
  end

  # Runs the same builder on both dialects and checks the SQL and the binds of the final method.
  def assert_compiles(sql, binds, final: :to_sql, postgres_sql: numbered(sql))
    assert_equal [sql, binds], yield(build(SQLITE)).public_send(final)
    assert_equal [postgres_sql, binds], yield(build(POSTGRES)).public_send(final)
  end

  # update_sql returns [sql, binds] itself, so the block gets the builder and gives the pair back.
  def assert_update(sql, binds)
    assert_equal [sql, binds], yield(build(SQLITE))
    assert_equal [numbered(sql), binds], yield(build(POSTGRES))
  end

  def build(dialect)
    Boto::Orm::Query.new(table: :orders, dialect: dialect)
  end

  def numbered(sql)
    index = 0
    sql.gsub("?") { "$#{index += 1}" }.tr("`", '"')
  end
end
