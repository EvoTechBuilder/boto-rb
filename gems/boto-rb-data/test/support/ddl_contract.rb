# frozen_string_literal: true

# The DDL checked on a real database, through pool.schema. The including test sets @pool in setup, defines
# sql_types (the TypeCatalog strings of its dialect) and its own dialect cases.
module DdlContract
  # Children before parents, so the cleanup drops them in an order the foreign keys allow.
  TABLES = %i[ddl_links ddl_orders ddl_customers ddl_types].freeze

  def drop_contract_tables
    (TABLES & @pool.schema.tables).each { @pool.execute("DROP TABLE #{it}") }
  end

  def test_create_table_with_an_id
    ddl.create_table(:ddl_customers) do
      primary_key(:id)
      column(:name, "text", null: false)
    end

    assert_equal %i[id name], column_names(:ddl_customers)
    assert column(:ddl_customers, :id).primary_key
    refute column(:ddl_customers, :name).null
  end

  def test_create_table_without_an_id_uses_the_composite_key
    ddl.create_table(:ddl_links) do
      column(:left_id, "integer")
      column(:right_id, "integer")
      primary_key(%i[left_id right_id])
    end

    assert_equal %i[left_id right_id], primary_key_names(:ddl_links)
  end

  def test_uuid_primary_key
    uuid = sql_types.fetch(:uuid)
    ddl.create_table(:ddl_customers) { column(:id, uuid, primary_key: true) }

    assert_equal %i[id], primary_key_names(:ddl_customers)
  end

  def test_every_catalog_type_creates_its_column
    types = sql_types
    ddl.create_table(:ddl_types) { types.each { |type, sql| column(type, sql) } }

    assert_equal types.keys, column_names(:ddl_types)
  end

  def test_not_null_refuses_null
    ddl.create_table(:ddl_customers) do
      primary_key(:id)
      column(:name, "text", null: false)
    end

    assert_raises(Boto::Orm::NotNullViolation) { @pool.execute("INSERT INTO ddl_customers (id) VALUES (1)") }
  end

  def test_default_fills_the_column
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:status, "integer", default: 3)
    end
    @pool.execute("INSERT INTO ddl_orders (id) VALUES (1)")

    assert_equal [[1, 3]], @pool.select("SELECT id, status FROM ddl_orders")
  end

  def test_unique_refuses_a_repeated_value
    ddl.create_table(:ddl_customers) do
      primary_key(:id)
      column(:code, "text", unique: true)
    end
    @pool.execute("INSERT INTO ddl_customers (id, code) VALUES (1, 'a')")

    assert_raises(Boto::Orm::UniqueViolation) { @pool.execute("INSERT INTO ddl_customers (id, code) VALUES (2, 'a')") }
  end

  def test_index_option_creates_a_named_index
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:code, "text", index: true)
    end

    index = index_named(:ddl_orders, :ddl_orders_code_index)
    assert_equal [:code], index.columns
    refute index.unique
  end

  def test_cascade_deletes_the_children
    create_customers_and_orders(on_delete: :cascade)
    insert_customer_and_order

    @pool.execute("DELETE FROM ddl_customers WHERE id = 1")

    assert_equal [[0]], @pool.select("SELECT count(*) FROM ddl_orders")
  end

  def test_restrict_refuses_to_delete_a_parent_with_children
    create_customers_and_orders(on_delete: :restrict)
    insert_customer_and_order

    assert_raises(Boto::Orm::ForeignKeyViolation) { @pool.execute("DELETE FROM ddl_customers WHERE id = 1") }
  end

  def test_add_column
    ddl.create_table(:ddl_customers) { primary_key(:id) }

    ddl.add_column(:ddl_customers, :note, "text")

    assert_includes column_names(:ddl_customers), :note
  end

  def test_add_column_unique_refuses_a_repeated_value
    ddl.create_table(:ddl_customers) { primary_key(:id) }
    ddl.add_column(:ddl_customers, :code, "text", unique: true)
    @pool.execute("INSERT INTO ddl_customers (id, code) VALUES (1, 'a')")

    assert_raises(Boto::Orm::UniqueViolation) { @pool.execute("INSERT INTO ddl_customers (id, code) VALUES (2, 'a')") }
  end

  def test_add_column_with_index_creates_the_index
    ddl.create_table(:ddl_customers) { primary_key(:id) }

    ddl.add_column(:ddl_customers, :code, "text", index: true)

    assert_includes index_names(:ddl_customers), :ddl_customers_code_index
  end

  def test_drop_column
    ddl.create_table(:ddl_customers) do
      primary_key(:id)
      column(:note, "text")
    end

    ddl.drop_column(:ddl_customers, :note)

    refute_includes column_names(:ddl_customers), :note
  end

  def test_drop_column_with_an_index_drops_the_index_too
    ddl.create_table(:ddl_customers) do
      primary_key(:id)
      column(:code, "text", index: true)
    end

    ddl.drop_column(:ddl_customers, :code)

    refute_includes index_names(:ddl_customers), :ddl_customers_code_index
    refute_includes column_names(:ddl_customers), :code
  end

  def test_rename_column
    ddl.create_table(:ddl_customers) do
      primary_key(:id)
      column(:old_name, "text")
    end

    ddl.rename_column(:ddl_customers, :old_name, :new_name)

    assert_equal %i[id new_name], column_names(:ddl_customers)
  end

  def test_add_index_and_drop_index
    ddl.create_table(:ddl_customers) do
      primary_key(:id)
      column(:code, "text")
    end

    ddl.add_index(:ddl_customers, [:code], name: "ddl_customers_code_idx", unique: true)
    index = index_named(:ddl_customers, :ddl_customers_code_idx)
    assert index.unique
    assert_equal [:code], index.columns

    ddl.drop_index(:ddl_customers, [:code], name: "ddl_customers_code_idx")
    assert_nil index_named(:ddl_customers, :ddl_customers_code_idx)
  end

  def test_add_foreign_key_adds_the_column_and_cascades
    ddl.create_table(:ddl_customers) { primary_key(:id) }
    ddl.create_table(:ddl_orders) { primary_key(:id) }

    ddl.add_foreign_key(:ddl_orders, :customer_id, :ddl_customers, type: "integer", on_delete: :cascade)
    insert_customer_and_order

    @pool.execute("DELETE FROM ddl_customers WHERE id = 1")

    assert_equal [[0]], @pool.select("SELECT count(*) FROM ddl_orders")
  end

  def test_alter_table_block_adds_the_foreign_key
    ddl.create_table(:ddl_customers) { primary_key(:id) }
    ddl.create_table(:ddl_orders) { primary_key(:id) }

    ddl.alter_table(:ddl_orders) { add_foreign_key(:customer_id, :ddl_customers, type: "integer") }

    assert_includes column_names(:ddl_orders), :customer_id
  end

  def test_drop_table
    ddl.create_table(:ddl_customers) { primary_key(:id) }

    ddl.drop_table(:ddl_customers)

    refute_includes @pool.schema.tables, :ddl_customers
  end

  def test_block_with_an_argument_receives_the_builder
    ddl.create_table(:ddl_customers) do |table|
      table.primary_key(:id)
      table.column(:name, "text")
    end

    assert_equal %i[id name], column_names(:ddl_customers)
  end

  def test_execute_runs_raw_sql
    ddl.execute("CREATE TABLE ddl_customers (id INTEGER PRIMARY KEY)")

    assert_includes @pool.schema.tables, :ddl_customers
  end

  def test_a_failing_statement_rolls_back_the_whole_create_table
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:code, "text")
      index(:code, name: "ddl_shared")
    end

    assert_raises(Boto::Orm::Error) do
      ddl.create_table(:ddl_customers) do
        primary_key(:id)
        column(:code, "text")
        index(:code, name: "ddl_shared")
      end
    end
    refute_includes @pool.schema.tables, :ddl_customers
  end

  private

  def ddl
    @pool.ddl
  end

  def column(table, name)
    @pool.schema.columns(table).find { it.name == name }
  end

  def column_names(table)
    @pool.schema.columns(table).map(&:name)
  end

  def primary_key_names(table)
    @pool.schema.columns(table).select(&:primary_key).map(&:name)
  end

  def index_names(table)
    @pool.schema.indexes(table).map(&:name)
  end

  def index_named(table, name)
    @pool.schema.indexes(table).find { it.name == name }
  end

  def create_customers_and_orders(on_delete:)
    ddl.create_table(:ddl_customers) { primary_key(:id) }
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      foreign_key(:customer_id, :ddl_customers, type: "integer", null: false, on_delete: on_delete)
    end
  end

  def insert_customer_and_order
    @pool.execute("INSERT INTO ddl_customers (id) VALUES (1)")
    @pool.execute("INSERT INTO ddl_orders (id, customer_id) VALUES (1, 1)")
  end
end
