# frozen_string_literal: true

require "test_helper"

class DdlTableBuilderTest < Minitest::Test
  def test_block_without_an_argument_runs_inside_the_builder
    table = Boto::Orm::Ddl::TableBuilder.build(:orders) { column(:code, "text") }

    assert_equal [:code], table.columns.map(&:name)
  end

  def test_block_with_an_argument_gets_the_builder
    table = Boto::Orm::Ddl::TableBuilder.build(:orders) { |builder| builder.column(:code, "text") }

    assert_equal [:code], table.columns.map(&:name)
  end

  def test_name_is_a_symbol_and_a_missing_block_gives_an_empty_table
    table = Boto::Orm::Ddl::TableBuilder.build("orders")

    assert_equal :orders, table.name
    assert_empty table.columns
  end

  def test_unknown_column_option_raises
    assert_raises(ArgumentError) do
      Boto::Orm::Ddl::TableBuilder.build(:orders) { column(:code, "text", nope: true) }
    end
  end

  def test_index_method_records_the_name_and_the_columns
    table = Boto::Orm::Ddl::TableBuilder.build(:orders) { index(:code, name: "orders_code", unique: true) }

    assert_equal [Boto::Orm::Ddl::IndexDef.new(table: :orders, name: "orders_code", columns: [:code], unique: true)],
                 table.indexes
  end

  def test_composite_key_marks_its_columns_not_null
    table = Boto::Orm::Ddl::TableBuilder.build(:links) do
      column(:a, "integer")
      primary_key(%w[a])
    end

    assert_equal [false], table.columns.map(&:null)
  end
end
