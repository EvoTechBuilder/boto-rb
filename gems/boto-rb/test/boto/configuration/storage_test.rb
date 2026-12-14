# frozen_string_literal: true

require "test_helper"
require "support/configuration_helpers"

module Boto
  class ConfigurationStorageTest < Minitest::Test
    include ConfigurationHelpers

    def config = Boto::Configuration.new(env_name: "test")

    def test_storage_is_nil_by_default
      assert_nil config.storage
    end

    def test_storage_keeps_a_symbol_name
      assert_equal :local, config.storage(:local).storage
    end

    def test_storage_turns_a_string_name_into_a_symbol
      assert_equal :local, config.storage("local").storage
    end

    def test_storage_returns_the_configuration_for_chaining
      configuration = config

      assert_same configuration, configuration.storage(:local)
    end

    def test_storage_rejects_names_that_are_not_symbols_or_strings
      [1, nil, false, [:local]].each do |value|
        error = assert_raises(ArgumentError) { config.storage(value) }

        assert_equal "app.storage expects the name of a service in config/storage.yml, got #{value.inspect}",
                     error.message
      end
    end

    def test_storage_rejects_an_empty_string
      error = assert_raises(ArgumentError) { config.storage("") }

      assert_equal 'app.storage expects the name of a service in config/storage.yml, got ""', error.message
    end

    def test_storage_after_the_build_is_an_error
      configuration = config
      configuration.plugins

      assert_raises(ArgumentError) { configuration.storage(:local) }
    end

    def test_plugins_receive_the_storage_name
      configuration = config.storage(:local)
      configuration.declare_plugin(ConfigurationTestPlugins::Other)

      assert_equal [:local], configuration.plugins.map(&:app_storage)
    end

    def test_plugins_receive_nil_without_app_storage
      configuration = config
      configuration.declare_plugin(ConfigurationTestPlugins::Other)

      assert_nil configuration.plugins.first.app_storage
    end

    def test_environment_app_file_overrides_the_app_file_storage
      Dir.mktmpdir do |dir|
        write_config(dir, "app.rb", "Boto.configure { |app| app.storage :local }\n")
        write_config(dir, "environments/development/app.rb", "Boto.configure { |app| app.storage :test }\n")

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")

        assert_equal :test, config.storage
      end
    end
  end
end
