# frozen_string_literal: true

require "test_helper"
require "support/ddl_generator_contract"

class DdlSqliteGeneratorTest < Minitest::Test
  include DdlGeneratorContract

  # The contract is written with PostgreSQL's double quotes; SQLite quotes names with backticks.
  def sql(text) = text.tr('"', "`")

  def quoted_names_sql = %(CREATE TABLE `a"b` (`c"d` integer))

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

    assert_equal [sql(%(ALTER TABLE "orders" ADD COLUMN "code" varchar(255))),
                  sql(%(CREATE UNIQUE INDEX "orders_code_key" ON "orders" ("code")))], statements
  end

  def test_drop_column_drops_the_indexes_that_hold_it_first
    indexes = [
      Boto::Orm::Index.new(name: :orders_code_index, columns: [:code], unique: false),
      Boto::Orm::Index.new(name: :orders_other_index, columns: [:other], unique: false)
    ]

    assert_equal [sql(%(DROP INDEX "orders_code_index")), sql(%(ALTER TABLE "orders" DROP COLUMN "code"))],
                 generator.drop_column(:orders, :code, indexes)
  end

  def test_drop_column_without_indexes_only_drops_the_column
    assert_equal [sql(%(ALTER TABLE "orders" DROP COLUMN "code"))], generator.drop_column(:orders, :code, [])
  end

  def test_rename_table
    assert_equal [sql(%(ALTER TABLE "orders__boto_rebuild" RENAME TO "orders"))],
                 generator.rename_table(:orders__boto_rebuild, :orders)
  end

  def test_copy_rows_names_the_same_columns_on_both_sides
    assert_equal [sql(%(INSERT INTO "new" ("id", "code") SELECT "id", "code" FROM "orders"))],
                 generator.copy_rows(:orders, :new, %i[id code])
  end

  private

  def column_def(name, sql_type, **)
    Boto::Orm::Ddl::ColumnDef.build(name, sql_type, **)
  end
end
