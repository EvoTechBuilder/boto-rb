# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::LegacyPluginConfigTest < Minitest::Test
  # Plugin classes named like the real ones: only the name and the scope matter to the warnings.
  module Fake
    class Health < Boto::Plugin
      scope :global
    end

    class Cors < Boto::Plugin
      scope :global
    end

    class Telemetry < Boto::Plugin
      scope :global
    end

    class Auth < Boto::Plugin
      scope :endpoint
    end

    class RateLimit < Boto::Plugin
      scope :endpoint
    end
  end

  NO_FILES_DIR = "/nonexistent-boto-project"
  PROJECT = "orders"
  ORDER_MESSAGE = Boto::CLI::Warnings::LegacyPluginConfig::ORDER_MESSAGE
  ENVIRONMENT_MESSAGE = Boto::CLI::Warnings::LegacyPluginConfig::ENVIRONMENT_FILE_MESSAGE
  USE_MESSAGE = Boto::CLI::Warnings::LegacyPluginConfig::USE_MESSAGE

  def test_no_warnings_for_a_config_with_nothing_to_report
    config = configuration(Fake::Health, Fake::Cors, Fake::Auth, Fake::RateLimit)

    assert_empty warnings(config)
  end

  def test_app_use_warns
    config = configuration_with_legacy_use(Fake::Health)

    assert_equal [format(USE_MESSAGE, project: PROJECT)], warnings(config)
  end

  def test_global_plugins_declared_out_of_order_warn
    config = configuration(Fake::Cors, Fake::Health)

    assert_equal [order_message(%w[cors health], %w[health cors])], warnings(config)
  end

  def test_global_plugins_in_legacy_order_do_not_warn
    config = configuration(Fake::Health, Fake::Cors)

    assert_empty warnings(config)
  end

  def test_endpoint_plugins_declared_out_of_order_warn
    config = configuration(Fake::RateLimit, Fake::Auth)

    assert_equal [order_message(%w[rate_limit auth], %w[auth rate_limit])], warnings(config)
  end

  def test_endpoint_plugins_in_legacy_order_do_not_warn
    config = configuration(Fake::Auth, Fake::RateLimit)

    assert_empty warnings(config)
  end

  def test_plugins_of_different_scopes_do_not_warn_when_declared_out_of_group_order
    config = configuration(Fake::Auth, Fake::Cors)

    assert_empty warnings(config)
  end

  def test_plugins_outside_the_legacy_order_are_ignored
    config = configuration(Fake::Health, Fake::Telemetry, Fake::Cors)

    assert_empty warnings(config)
  end

  def test_out_of_order_legacy_plugins_warn_around_a_plugin_outside_the_order
    config = configuration(Fake::Cors, Fake::Telemetry, Fake::Health)

    assert_equal [order_message(%w[cors health], %w[health cors])], warnings(config)
  end

  def test_environment_files_warn_one_per_file_in_any_environment
    Dir.mktmpdir do |dir|
      write(dir, "config/environments/staging.rb")
      write(dir, "config/environments/development.rb")

      assert_equal [environment_message("development"), environment_message("staging")],
                   warnings(configuration, dir: dir)
    end
  end

  def test_environment_folder_does_not_warn
    Dir.mktmpdir do |dir|
      write(dir, "config/environments/development/plugins.rb")

      assert_empty warnings(configuration, dir: dir)
    end
  end

  def test_order_is_not_checked_without_a_configuration
    assert_empty warnings(nil)
  end

  private

  def configuration(*classes)
    config = Boto::Configuration.new(env_name: "production")
    classes.each { config.declare_plugin(_1) }
    config
  end

  def configuration_with_legacy_use(*classes)
    config = Boto::Configuration.new(env_name: "production")
    config.with_phase(:app) { classes.each { config.use(_1) } }
    config
  end

  def warnings(config, dir: NO_FILES_DIR)
    Boto::CLI::Warnings::LegacyPluginConfig.new(project: PROJECT, dir: dir, configuration: config).warnings
  end

  def order_message(current, legacy)
    format(ORDER_MESSAGE, project: PROJECT, current: current.join(", "), legacy: legacy.join(", "))
  end

  def environment_message(env)
    format(ENVIRONMENT_MESSAGE, project: PROJECT, env: env)
  end

  def write(dir, relative_path)
    path = File.join(dir, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "# no plugins\n")
  end
end
