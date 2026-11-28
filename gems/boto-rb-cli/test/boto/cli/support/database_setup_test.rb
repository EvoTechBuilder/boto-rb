# frozen_string_literal: true

require "test_helper"
require "erb"
require "tmpdir"
require "yaml"

class Boto::CLI::DatabaseSetupTest < Minitest::Test
  def test_generates_the_config_for_the_driver_with_the_erb_left_for_the_runtime
    Dir.mktmpdir do |dir|
      files = database_setup(:sqlite).generate(dir)

      assert_equal ["config/database.yml"], files
      config = File.read(File.join(dir, "config", "database.yml"))
      assert_includes config, %(<%= env.fetch("DATABASE_URL", "sqlite://db/test.sqlite3") %>)
      assert_includes config, "# Database of catalogo."
    end
  end

  def test_defaults_name_the_solution_and_project_in_each_environment
    Dir.mktmpdir do |dir|
      database_setup(:postgres).generate(dir)
      config = File.read(File.join(dir, "config", "database.yml"))

      assert_includes config, "postgres://localhost/loja_catalogo_development"
      assert_includes config, "postgres://localhost/loja_catalogo_test"
    end
  end

  def test_rendered_config_takes_the_url_and_pool_from_the_env
    Dir.mktmpdir do |dir|
      database_setup(:mysql).generate(dir)
      config = render(File.join(dir, "config", "database.yml"),
                      env: { "DATABASE_URL" => "mysql2://db/x", "DB_POOL" => "3" })

      assert_equal %w[development test production], config.keys
      assert_equal ["mysql2://db/x"] * 3, config.values.map { |block| block["url"] }
      assert_equal [5, 5, 3], config.values.map { |block| block["pool"] }
    end
  end

  def test_gems_are_the_ones_of_the_driver
    assert_equal %w[boto-rb-data sqlite3], database_setup(:sqlite).gems.keys
  end

  private

  def database_setup(driver)
    Boto::CLI::DatabaseSetup.new(solution: "loja", project: "catalogo", driver: driver)
  end

  def render(path, env:)
    YAML.safe_load(ERB.new(File.read(path)).result_with_hash(env: env), permitted_classes: [], aliases: false)
  end
end
