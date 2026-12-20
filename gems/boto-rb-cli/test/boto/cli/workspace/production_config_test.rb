# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

class Boto::CLI::ProductionConfigTest < Minitest::Test
  KEY = "BOTO_TEST_CORP_ISSUER"
  BOTOFILE = %(solution "shop"\nproject "orders", template: :webapi\n)
  PLUGINS = <<~RUBY.freeze
    Boto::Plugin.configure do |plugin|
      plugin.use :health
      plugin.use :cors, origins: [plugin.env.fetch("#{KEY}")]
    end
  RUBY

  def setup
    @cwd = Dir.mktmpdir
    write("Botofile", BOTOFILE)
    write("apps/orders/config/plugins.rb", PLUGINS)
  end

  def teardown
    FileUtils.remove_entry(@cwd)
  end

  def test_key_only_in_the_project_development_file_is_used
    write("apps/orders/.env.development.local", "#{KEY}=https://corp.example\n")

    result = production_config.configuration("orders")

    assert result.config.declared?(:cors)
    assert_equal [KEY], result.fallback_keys
  end

  def test_key_only_in_the_solution_development_file_is_used
    write(".env.development.local", "#{KEY}=https://corp.example\n")

    assert_equal [KEY], production_config.configuration("orders").fallback_keys
  end

  def test_project_development_file_wins_over_the_solution_one
    write(".env.development.local", "#{KEY}=https://root.example\n")
    write("apps/orders/.env.development.local", "#{KEY}=https://project.example\n")
    write("apps/orders/config/plugins.rb", <<~RUBY)
      Boto::Plugin.configure do |plugin|
        raise "root value wins" unless plugin.env.fetch("#{KEY}") == "https://project.example"
        plugin.use :health
      end
    RUBY

    assert_equal [KEY], production_config.configuration("orders").fallback_keys
  end

  def test_key_in_no_file_raises_key_error
    error = assert_raises(KeyError) { production_config.configuration("orders") }

    assert_equal KEY, error.key
  end

  def test_key_in_the_production_file_needs_no_fallback
    write("apps/orders/.env.production", "#{KEY}=https://corp.example\n")

    assert_empty production_config.configuration("orders").fallback_keys
  end

  def test_project_without_plugin_env_needs_no_fallback
    write("apps/orders/config/plugins.rb", "Boto::Plugin.configure { |plugin| plugin.use :health }\n")

    assert_empty production_config.configuration("orders").fallback_keys
  end

  def test_with_app_yields_the_app_with_the_fallback_key
    write("apps/orders/.env.development.local", "#{KEY}=https://corp.example\n")

    names = production_config.with_app("orders") { |app| app.plugins.map { it.class.plugin_name } }

    assert_includes names, :cors
  end

  def test_configuration_is_read_once_per_project
    write("apps/orders/.env.development.local", "#{KEY}=https://corp.example\n")
    config = production_config

    assert_same config.configuration("orders"), config.configuration("orders")
  end

  private

  def production_config
    plan = Boto::Botofile.load(File.join(@cwd, "Botofile"))
    Boto::CLI::Workspace::ProductionConfig.new(plan, root: @cwd, env: {})
  end

  def write(relative_path, content)
    path = File.join(@cwd, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
