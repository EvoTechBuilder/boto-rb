# frozen_string_literal: true

require "test_helper"
require "support/add_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddDatabaseTest < Minitest::Test
  include AddCommandHelpers

  def test_webapi_generates_database_config_with_env_placeholders
    with_solution do |dir|
      out = StringIO.new
      add_command(%w[webapi api], cwd: dir, out: out).call

      config = read(dir, "apps/api/config/database.yml")
      assert_includes config, %(<%= env.fetch("DATABASE_URL", "sqlite://db/development.sqlite3") %>)
      assert_includes config, %(<%= env.fetch("DATABASE_URL", "sqlite://db/test.sqlite3") %>)
      assert_includes out.string, "create apps/api/config/database.yml"
      config = rendered_database(dir, "api", { "DATABASE_URL" => "sqlite://db/api.sqlite3", "DB_POOL" => "3" })
      assert_equal ["sqlite://db/api.sqlite3"] * 3, %w[development test production].map { |env_name|
        config[env_name]["url"]
      }
    end
  end

  def test_database_config_follows_the_botofile_driver
    with_solution do |dir|
      File.write(File.join(dir, "Botofile"), read(dir, "Botofile").sub("database :sqlite", "database :postgres"))

      add_command(%w[webapi api], cwd: dir).call

      assert_includes read(dir, "apps/api/config/database.yml"), "postgres://localhost/shop_api_test"
    end
  end

  def test_database_config_is_rendered_from_the_env_in_production
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      config = rendered_database(dir, "api", { "DATABASE_URL" => "postgres://db/api", "DB_POOL" => "3" })
      assert_equal({ "url" => "postgres://db/api", "pool" => 3 }, config["production"])
    end
  end

  def test_database_gems_missing_from_the_gemfile_are_added_with_a_note
    with_solution do |dir|
      File.write(File.join(dir, "Gemfile"), %(source "https://rubygems.org"\n))
      out = StringIO.new

      add_command(%w[webapi api], cwd: dir, out: out).call

      gemfile = read(dir, "Gemfile")
      assert_includes gemfile, %(gem "boto-rb-data", "~> #{Boto::CLI::VERSION}")
      assert_includes gemfile, %(gem "sqlite3", "~> 2.0")
      assert_includes out.string, "update Gemfile"
      assert_includes out.string, "Run bundle install to install the database gems."
    end
  end
end
