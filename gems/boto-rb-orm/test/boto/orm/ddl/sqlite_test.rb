# frozen_string_literal: true

require "test_helper"
require "support/ddl_generator_contract"

class DdlSqliteGeneratorTest < Minitest::Test
  include DdlGeneratorContract

  def generator
    @generator ||= Boto::Orm::Ddl::Sqlite.new(Boto::Orm::Dialects::Sqlite::INSTANCE)
  end

  def identity_definition
    "integer NOT NULL PRIMARY KEY AUTOINCREMENT"
  end

  def booleans
    { true => "1", false => "0" }
  end

  def test_add_column_with_unique_becomes_a_unique_index
    statements = generator.add_column(:orders, column_def(:code, "varchar(255)", unique: true))

    assert_equal [%(ALTER TABLE "orders" ADD COLUMN "code" varchar(255)),
                  %(CREATE UNIQUE INDEX "orders_code_key" ON "orders" ("code"))], statements
  end

  def test_drop_column_drops_the_indexes_that_hold_it_first
    indexes = [
      Boto::Orm::Index.new(name: :orders_code_index, columns: [:code], unique: false),
      Boto::Orm::Index.new(name: :orders_other_index, columns: [:other], unique: false)
    ]

    assert_equal [%(DROP INDEX "orders_code_index"), %(ALTER TABLE "orders" DROP COLUMN "code")],
                 generator.drop_column(:orders, :code, indexes)
  end

  def test_drop_column_without_indexes_only_drops_the_column
    assert_equal [%(ALTER TABLE "orders" DROP COLUMN "code")], generator.drop_column(:orders, :code, [])
  end

  def test_add_foreign_key_is_refused_until_the_table_rebuild_exists
    foreign_key = Boto::Orm::Ddl::ForeignKeyDef.new(column: :customer_id, target: :customers, on_delete: nil)
    error = assert_raises(NotImplementedError) do
      generator.add_foreign_key(:orders, column_def(:customer_id, "integer"), foreign_key)
    end

    assert_includes error.message, "task 9b"
  end

  private

  def column_def(name, sql_type, **options)
    Boto::Orm::Ddl::ColumnDef.build(name, sql_type, **options)
  end
end
