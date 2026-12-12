# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"
require "support/ddl_contract"

class DdlSqliteTest < Minitest::Test
  include DdlContract

  def setup
    @dir = Dir.mktmpdir
    @pool = Boto::Orm.connect("sqlite:#{File.join(@dir, "ddl.sqlite3")}")
  end

  def teardown
    drop_contract_tables
    @pool.disconnect
    FileUtils.remove_entry(@dir)
  end

  def sql_types
    { string: "varchar(255)", text: "text", integer: "integer", bigint: "integer", float: "double precision",
      decimal: "numeric(10,2)", boolean: "boolean", date: "date", time: "timestamp", json: "text",
      uuid: "varchar(36)" }
  end

  def test_database_type_is_sqlite
    assert_equal :sqlite, ddl.database_type
  end

  def test_add_foreign_key_is_not_implemented_until_the_table_rebuild_exists
    ddl.create_table(:ddl_customers) { primary_key(:id) }
    ddl.create_table(:ddl_orders) { primary_key(:id) }

    assert_raises(NotImplementedError) do
      ddl.add_foreign_key(:ddl_orders, :customer_id, :ddl_customers, type: "integer")
    end
  end

  def test_alter_table_refuses_a_foreign_key_the_same_way
    ddl.create_table(:ddl_customers) { primary_key(:id) }
    ddl.create_table(:ddl_orders) { primary_key(:id) }

    assert_raises(NotImplementedError) do
      ddl.alter_table(:ddl_orders) { add_foreign_key(:customer_id, :ddl_customers, type: "integer") }
    end
  end
end

class DdlPostgresTest < Minitest::Test
  include DdlContract

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip)
  end

  def teardown
    return unless @pool

    drop_contract_tables
    @pool.disconnect
  end

  def sql_types
    { string: "varchar(255)", text: "text", integer: "integer", bigint: "bigint", float: "double precision",
      decimal: "numeric(10,2)", boolean: "boolean", date: "date", time: "timestamp", json: "jsonb", uuid: "uuid" }
  end

  def test_database_type_is_postgres
    assert_equal :postgres, ddl.database_type
  end

  def test_add_foreign_key_adds_the_column_and_cascades
    ddl.create_table(:ddl_customers) { primary_key(:id) }
    ddl.create_table(:ddl_orders) { primary_key(:id) }

    ddl.add_foreign_key(:ddl_orders, :customer_id, :ddl_customers, type: "integer", on_delete: :cascade)
    insert_customer_and_order_with_reference

    @pool.execute("DELETE FROM ddl_customers WHERE id = 1")

    assert_equal [[0]], @pool.select("SELECT count(*) FROM ddl_orders")
  end

  def test_alter_table_block_adds_the_foreign_key
    ddl.create_table(:ddl_customers) { primary_key(:id) }
    ddl.create_table(:ddl_orders) { primary_key(:id) }

    ddl.alter_table(:ddl_orders) { add_foreign_key(:customer_id, :ddl_customers, type: "integer") }

    assert_includes @pool.schema.columns(:ddl_orders).map(&:name), :customer_id
  end

  private

  def insert_customer_and_order_with_reference
    @pool.execute("INSERT INTO ddl_customers (id) VALUES (1)")
    @pool.execute("INSERT INTO ddl_orders (id, customer_id) VALUES (1, 1)")
  end
end
