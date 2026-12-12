# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class Boto::CLI::Warnings::MysqlDatabaseTest < Minitest::Test
  PROJECT = "orders"
  MESSAGE = "apps/orders/config/database.yml uses MySQL; Boto 3.0 supports only SQLite and PostgreSQL " \
            "(see proposal 0071)"

  def test_mysql2_url_warns
    assert_equal [MESSAGE], warnings_for("default: <%= ENV['DATABASE_URL'] %>\ntest:\n  url: mysql2://localhost/app\n")
  end

  def test_trilogy_adapter_warns
    assert_equal [MESSAGE], warnings_for("development:\n  adapter: trilogy\n  database: app\n")
  end

  def test_postgres_config_has_no_warnings
    assert_empty warnings_for("development:\n  adapter: postgresql\n  url: postgres://localhost/app\n")
  end

  def test_missing_database_yml_has_no_warnings
    assert_empty warnings_for(nil)
  end

  private

  def warnings_for(config)
    Dir.mktmpdir do |dir|
      write_config(dir, config) if config
      Boto::CLI::Warnings::MysqlDatabase.new(project: project, dir: dir).warnings
    end
  end

  def write_config(dir, config)
    FileUtils.mkdir_p(File.join(dir, "config"))
    File.write(File.join(dir, "config", "database.yml"), config)
  end

  def project
    Boto::Project.new(name: PROJECT, template: :webapi, refs: [], line: 1)
  end
end
