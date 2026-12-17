# frozen_string_literal: true

require "bigdecimal"
require "date"

# The statements both generators share; the including test defines `generator`, `identity_definition`, `booleans`
# and `sql`, which turns the PostgreSQL quotes of the expected text into its dialect's.
module DdlGeneratorContract
  DEFAULT_LITERALS = {
    nil => "NULL",
    42 => "42",
    1.5 => "1.5",
    BigDecimal("12.50") => "12.5",
    "it's" => "'it''s'",
    Date.new(2024, 1, 2) => "'2024-01-02'",
    Time.utc(2024, 1, 2, 3, 4, 5, 123_456) => "'2024-01-02 03:04:05.123456'",
    Time.new(2024, 1, 2, 0, 0, 0, "-03:00") => "'2024-01-02 03:00:00.000000'"
  }.freeze

  def test_create_table_with_an_integer_id
    assert_equal [sql(%(CREATE TABLE "orders" ("id" #{identity_definition})))], create { primary_key(:id) }
  end

  def test_create_table_with_a_uuid_primary_key
    assert_equal [sql(%(CREATE TABLE "orders" ("id" varchar(36) NOT NULL PRIMARY KEY)))],
                 create { column(:id, "varchar(36)", primary_key: true) }
  end

  def test_column_options_come_in_order
    assert_equal [sql(%(CREATE TABLE "orders" ("code" varchar(255) NOT NULL DEFAULT 'new' UNIQUE)))],
                 create { column(:code, "varchar(255)", null: false, default: "new", unique: true) }
  end

  def test_index_option_and_index_method_create_their_indexes
    statements = create do
      column(:code, "text", index: true)
      column(:a, "integer")
      column(:b, "integer")
      index(%i[a b], unique: true, name: "orders_ab")
    end

    assert_equal [sql(%(CREATE TABLE "orders" ("code" text, "a" integer, "b" integer))),
                  sql(%(CREATE UNIQUE INDEX "orders_ab" ON "orders" ("a", "b"))),
                  sql(%(CREATE INDEX "orders_code_index" ON "orders" ("code")))], statements
  end

  def test_composite_primary_key_makes_its_columns_not_null
    statements = create do
      column(:a, "integer")
      column(:b, "integer")
      primary_key(%i[a b])
    end

    assert_equal [sql(%(CREATE TABLE "orders" ("a" integer NOT NULL, "b" integer NOT NULL, PRIMARY KEY ("a", "b"))))],
                 statements
  end

  def test_composite_primary_key_needs_its_columns_declared_before_it
    error = assert_raises(ArgumentError) do
      create do
        column(:a, "integer")
        primary_key(%i[a b])
      end
    end

    assert_includes error.message, "b"
  end

  def test_foreign_key_adds_the_column_and_the_constraint
    statements = create do
      primary_key(:id)
      foreign_key(:customer_id, :customers, type: "integer", null: false, on_delete: :cascade)
    end

    expected = "CREATE TABLE \"orders\" (\"id\" #{identity_definition}, \"customer_id\" integer NOT NULL, " \
               'FOREIGN KEY ("customer_id") REFERENCES "customers" ("id") ON DELETE CASCADE)'

    assert_equal [sql(expected)], statements
  end

  def test_each_on_delete_action_has_its_clause
    { restrict: "RESTRICT", cascade: "CASCADE", set_null: "SET NULL" }.each do |action, clause|
      sql = create { foreign_key(:parent_id, :parents, type: "integer", on_delete: action) }.first

      assert sql.end_with?("ON DELETE #{clause})"), action.inspect
    end
  end

  def test_foreign_key_without_on_delete_has_no_clause
    statement = create { foreign_key(:parent_id, :parents, type: "integer") }.first

    assert statement.end_with?(sql('REFERENCES "parents" ("id"))'))
  end

  def test_unknown_on_delete_lists_the_valid_actions
    error = assert_raises(ArgumentError) do
      create { foreign_key(:parent_id, :parents, type: "integer", on_delete: :nullify) }
    end

    assert_includes error.message, "restrict, cascade, set_null"
  end

  def test_default_literals
    expected = DEFAULT_LITERALS.merge(true => booleans.fetch(true), false => booleans.fetch(false))

    expected.each do |value, literal|
      statement = create { column(:v, "text", default: value) }.first

      assert_equal sql(%(CREATE TABLE "orders" ("v" text DEFAULT #{literal}))), statement, value.inspect
    end
  end

  def test_defaults_without_a_plain_literal_raise
    [:draft, Float::NAN, DateTime.new(2024, 1, 2, 3, 4, 5)].each do |value|
      assert_raises(ArgumentError) { create { column(:v, "text", default: value) } }
    end
  end

  def test_quotes_inside_names_are_doubled
    statements = generator.create_table(Boto::Orm::Ddl::TableBuilder.build(:'a"b') { column(:'c"d', "integer") })

    assert_equal [quoted_names_sql], statements
  end

  def test_add_column
    assert_equal [sql(%(ALTER TABLE "orders" ADD COLUMN "note" text))],
                 generator.add_column(:orders, column_def(:note, "text"))
  end

  def test_add_column_with_index
    assert_equal [sql(%(ALTER TABLE "orders" ADD COLUMN "code" text)), sql(%(CREATE INDEX "orders_code_index" ON "orders" ("code")))],
                 generator.add_column(:orders, column_def(:code, "text", index: true))
  end

  def test_rename_column
    assert_equal [sql(%(ALTER TABLE "orders" RENAME COLUMN "a" TO "b"))], generator.rename_column(:orders, :a, :b)
  end

  def test_add_and_drop_index
    index = Boto::Orm::Ddl::IndexDef.new(table: :orders, name: "orders_a", columns: [:a], unique: false)

    assert_equal [sql(%(CREATE INDEX "orders_a" ON "orders" ("a")))], generator.add_index(index)
    assert_equal [sql(%(DROP INDEX "orders_a"))], generator.drop_index("orders_a")
  end

  def test_drop_table
    assert_equal [sql(%(DROP TABLE "orders"))], generator.drop_table(:orders)
  end

  private

  def create(&)
    generator.create_table(Boto::Orm::Ddl::TableBuilder.build(:orders, &))
  end

  def column_def(name, sql_type, **)
    Boto::Orm::Ddl::ColumnDef.build(name, sql_type, **)
  end
end
