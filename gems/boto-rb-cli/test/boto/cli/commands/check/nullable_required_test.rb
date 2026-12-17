# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"
require "boto/database"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckNullableRequiredTest < Minitest::Test
  include CheckCommandHelpers

  DATABASE_FILE = "orders.sqlite3"
  MODEL_SOURCE = <<~RUBY
    class Orders::Purchase < Boto::Model
      timestamps false
      field :email, String
    end
  RUBY
  REPOSITORY_SOURCE = <<~RUBY
    class Orders::PurchaseRepository < Boto::Repository
      entity Orders::Purchase
      table :purchases
    end
  RUBY
  WARNING = "Orders::PurchaseRepository: field :email is required, but column purchases.email accepts NULL; " \
            "reads check it on every row (add null: false in a migration)"

  def test_required_field_on_a_nullable_column_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_purchases(cwd, "email VARCHAR(255)")

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes err, WARNING
    end
  end

  def test_not_null_column_does_not_warn
    Dir.mktmpdir do |cwd|
      write_purchases(cwd, "email VARCHAR(255) NOT NULL")

      _status, _out, err = check_result(cwd)

      refute_includes err, "accepts NULL"
    end
  end

  def test_project_without_database_yml_does_not_warn
    Dir.mktmpdir do |cwd|
      write_purchases(cwd, "email VARCHAR(255)")
      FileUtils.rm(File.join(cwd, "apps/orders/config/database.yml"))

      _status, _out, err = check_result(cwd)

      refute_includes err, "accepts NULL"
    end
  end

  def test_missing_table_does_not_warn
    Dir.mktmpdir do |cwd|
      write_purchases(cwd, nil)

      _status, _out, err = check_result(cwd)

      refute_includes err, "accepts NULL"
    end
  end

  private

  # The orders project reads a SQLite file with a purchases table, when columns is given.
  def write_purchases(cwd, columns)
    write_solution(cwd)
    write(cwd, "apps/orders/src/models/purchase.rb", MODEL_SOURCE)
    write(cwd, "apps/orders/src/repositories/purchase_repository.rb", REPOSITORY_SOURCE)
    path = File.join(cwd, DATABASE_FILE)
    write(cwd, "apps/orders/config/database.yml", "development:\n  url: #{"sqlite://#{path}".inspect}\n")
    create_table(path, columns) if columns
  end

  def create_table(path, columns)
    pool = Boto::Orm.connect(Boto::Database::SqliteUrl.from_path(path))
    pool.execute("CREATE TABLE purchases (id INTEGER PRIMARY KEY, #{columns})")
  ensure
    pool&.disconnect
  end
end
