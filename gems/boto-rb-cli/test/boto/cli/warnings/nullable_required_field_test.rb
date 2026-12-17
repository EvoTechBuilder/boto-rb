# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "boto/database"

class Boto::CLI::Warnings::NullableRequiredFieldTest < Minitest::Test
  MESSAGE = "Orders::OrderRepository: field :email is required, but column orders.email accepts NULL; " \
            "reads check it on every row (add null: false in a migration)"
  REPOSITORY = Struct.new(:name, :entity_class, :table_name)
  ORDER = Class.new(Boto::Model) do
    field :email, String
    field :note, String, required: false
  end
  ENTITY = Data.define(:email)

  def test_required_field_on_a_nullable_column_warns
    with_database("CREATE TABLE orders (id INTEGER PRIMARY KEY, email VARCHAR(255), note VARCHAR(255))") do |pool|
      assert_equal [MESSAGE], warnings_for(ORDER, pool)
    end
  end

  def test_required_field_with_not_null_column_does_not_warn
    sql = "CREATE TABLE orders (id INTEGER PRIMARY KEY, email VARCHAR(255) NOT NULL, note VARCHAR(255))"
    with_database(sql) do |pool|
      assert_empty warnings_for(ORDER, pool)
    end
  end

  def test_data_entity_does_not_warn
    with_database("CREATE TABLE orders (id INTEGER PRIMARY KEY, email VARCHAR(255))") do |pool|
      assert_empty warnings_for(ENTITY, pool)
    end
  end

  def test_without_database_there_are_no_warnings
    assert_empty Boto::CLI::Warnings::NullableRequiredField.new(repositories: [repository(ORDER)], database: nil)
                                                           .warnings
  end

  def test_missing_table_has_no_warnings
    with_database("CREATE TABLE other (id INTEGER PRIMARY KEY)") do |pool|
      assert_empty warnings_for(ORDER, pool)
    end
  end

  private

  def warnings_for(entity_class, pool)
    Boto::CLI::Warnings::NullableRequiredField.new(repositories: [repository(entity_class)], database: pool).warnings
  end

  def repository(entity_class)
    REPOSITORY.new("Orders::OrderRepository", entity_class, :orders)
  end

  # A real SQLite file, so the columns and their NULL flags come from the database as the check reads them.
  def with_database(sql)
    Dir.mktmpdir do |dir|
      pool = Boto::Orm.connect(Boto::Database::SqliteUrl.from_path(File.join(dir, "app.sqlite3")))
      pool.execute(sql)
      yield pool
    ensure
      pool&.disconnect
    end
  end
end
