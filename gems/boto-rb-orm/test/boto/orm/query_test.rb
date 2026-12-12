# frozen_string_literal: true

require "test_helper"

class QueryTest < Minitest::Test
  SQLITE = Boto::Orm::Dialects::Sqlite::INSTANCE

  # Records every call the finals make, so the tests check what reached the executor.
  class RecordingExecutor
    attr_reader :calls

    def initialize
      @calls = []
    end

    def all(query, **options)
      record(:all, query, options)
    end

    def first(query, **options)
      record(:first, query, options)
    end

    def count(query)
      record(:count, query)
    end

    def exists?(query)
      record(:exists?, query)
    end

    def delete(query)
      record(:delete, query)
    end

    private

    def record(name, query, options = {})
      @calls << [name, query, options]
      :result
    end
  end

  def query(**options)
    Boto::Orm::Query.new(table: :orders, dialect: SQLITE, **options)
  end

  def test_steps_return_new_queries_and_leave_the_base_alone
    base = query.where(a: 1)
    left = base.where(b: 2)
    right = base.where(c: 3)

    assert_equal ['SELECT * FROM "orders" WHERE "a" = ? AND "b" = ?', [1, 2]], left.to_sql
    assert_equal ['SELECT * FROM "orders" WHERE "a" = ? AND "c" = ?', [1, 3]], right.to_sql
    assert_equal ['SELECT * FROM "orders" WHERE "a" = ?', [1]], base.to_sql
  end

  def test_query_and_its_state_are_frozen
    base = query.where(a: 1).order(:a)

    assert_predicate base, :frozen?
    assert_predicate base.clauses, :frozen?
    assert_predicate base.clauses.wheres, :frozen?
    assert_predicate base.clauses.orders, :frozen?
  end

  def test_column_callable_validates_and_translates_names
    translate = ->(name) { name == :title ? :name : raise(ArgumentError, "unknown column #{name}") }
    scoped = query(column: translate)

    assert_equal ['SELECT * FROM "orders" WHERE "name" = ?', ["x"]], scoped.where(title: "x").to_sql
    assert_raises(ArgumentError) { scoped.where(secret: 1) }
  end

  def test_column_error_is_not_swallowed
    refusing = query(column: ->(name) { raise Boto::Orm::Error, "no #{name}" })

    assert_raises(Boto::Orm::Error) { refusing[:title] }
  end

  def test_without_column_only_symbols_are_names
    assert_raises(ArgumentError) { query[:title.to_s] }
    assert_raises(ArgumentError) { query.order("title") }
  end

  def test_table_must_be_a_symbol
    assert_raises(ArgumentError) { Boto::Orm::Query.new(table: "orders", dialect: SQLITE) }
  end

  def test_where_needs_exactly_one_of_expression_or_filters
    assert_raises(ArgumentError) { query.where }
    assert_raises(ArgumentError) { query.where(query[:a] == 1, b: 2) }
    assert_raises(ArgumentError) { query.where("a = 1") }
  end

  def test_nil_range_has_no_bounds
    assert_raises(ArgumentError) { query.where(a: nil..nil) }
  end

  def test_limit_and_offset_take_integers_from_zero
    assert_raises(ArgumentError) { query.limit(-1) }
    assert_raises(ArgumentError) { query.offset("1") }
    assert_equal ['SELECT * FROM "orders" LIMIT ?', [0]], query.limit(0).to_sql
  end

  def test_raw_fragment_must_match_its_binds
    assert_raises(ArgumentError) { query.sql("a = ? AND b = ?", 1) }
    assert_raises(ArgumentError) { query.sql("a = ?", 1, 2) }
    assert_raises(ArgumentError) { query.sql(:a) }
  end

  def test_delete_without_where_is_refused_before_the_executor
    executor = RecordingExecutor.new
    scoped = query(executor: executor)

    assert_raises(ArgumentError) { scoped.delete }
    assert_raises(ArgumentError) { scoped.delete_sql }
    assert_empty executor.calls
  end

  def test_finals_without_executor_raise
    base = query.where(a: 1)

    assert_raises(Boto::Orm::Error) { base.all }
    assert_raises(Boto::Orm::Error) { base.first }
    assert_raises(Boto::Orm::Error) { base.count }
    assert_raises(Boto::Orm::Error) { base.exists? }
    assert_raises(Boto::Orm::Error) { base.delete }
  end

  def test_finals_hand_the_query_to_the_executor
    executor = RecordingExecutor.new
    base = query(executor: executor).where(a: 1)

    base.all(includes: :items)
    base.first
    base.count
    base.exists?
    base.delete

    assert_equal %i[all first count exists? delete], executor.calls.map(&:first)
    assert_equal({ includes: :items }, executor.calls[0][2])
  end

  def test_first_passes_a_query_with_limit_one
    executor = RecordingExecutor.new

    query(executor: executor).first

    assert_equal 1, executor.calls.first[1].clauses.limit_value
  end

  def test_order_accepts_symbols_and_column_directions
    ordered = query.order(:a, query[:b].desc)

    assert_equal ['SELECT * FROM "orders" ORDER BY "a" ASC, "b" DESC', []], ordered.to_sql
  end
end
