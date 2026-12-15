# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"
require "support/ddl_contract"

class DdlSqliteTest < Minitest::Test
  include DdlContract

  def setup
    @dir = Dir.mktmpdir
    @pool = Boto::Orm.connect("sqlite:#{File.join(@dir, 'ddl.sqlite3')}")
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
end
