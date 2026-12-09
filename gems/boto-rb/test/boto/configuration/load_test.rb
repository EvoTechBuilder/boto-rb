# frozen_string_literal: true

require "test_helper"
require "support/configuration_helpers"

module Boto
  class ConfigurationLoadTest < Minitest::Test
    include ConfigurationHelpers

    def test_load_of_missing_file_gives_empty_config
      config = Boto::Configuration.load("/no/such/dir/app.rb", env_name: "production")

      assert_empty config.plugins
      assert_equal "production", config.env_name
    end

    def test_load_evaluates_file_with_plugin_configure
      Dir.mktmpdir do |dir|
        path = write_app(dir, <<~RUBY)
          Boto::Plugin.configure do |plugin|
            plugin.use ConfigurationTestPlugins::Allowing, allow: %w[api.loja.com]
          end
        RUBY

        config = Boto::Configuration.load(path, env_name: "development")

        assert_equal %w[api.loja.com], config.plugin(:allowing).allow
        assert_equal "development", config.env_name
      end
    end

    def test_configure_outside_boot_raises
      error = assert_raises(Boto::Configuration::OutsideBootError) { Boto.configure { |_app| } }

      assert_equal "config blocks must run while a project boots (config/app.rb, config/plugins.rb)", error.message
    end

    def test_load_restores_outer_configuration_after_success
      outer = Boto::Configuration.new(env_name: "outer")

      with_current(outer) do
        Dir.mktmpdir do |dir|
          Boto::Configuration.load(write_app(dir, "Boto.configure { |_app| }\n"), env_name: "test")
        end

        assert_same outer, Thread.current[CURRENT_KEY]
      end
    end

    def test_load_of_missing_file_keeps_outer_configuration
      outer = Boto::Configuration.new(env_name: "outer")

      with_current(outer) do
        Boto::Configuration.load("/no/such/dir/app.rb", env_name: "test")

        assert_same outer, Thread.current[CURRENT_KEY]
      end
    end

    def test_load_restores_outer_configuration_when_file_raises
      outer = Boto::Configuration.new(env_name: "outer")

      with_current(outer) do
        Dir.mktmpdir do |dir|
          path = write_app(dir, "raise ArgumentError, 'broken app.rb'\n")

          assert_raises(ArgumentError) { Boto::Configuration.load(path, env_name: "test") }
        end

        assert_same outer, Thread.current[CURRENT_KEY]
      end
    end

    def test_env_is_the_object_given_to_configuration
      env = Object.new
      config = Boto::Configuration.new(env_name: "test", env: env)

      assert_same env, config.env
    end

    def test_env_is_nil_when_not_given
      assert_nil @config.env
    end

    def test_load_gives_config_files_access_to_env
      Dir.mktmpdir do |dir|
        path = write_app(dir, <<~RUBY)
          Boto::Plugin.configure do |plugin|
            plugin.use ConfigurationTestPlugins::Allowing, allow: [plugin.env.fetch("ALLOWED")]
          end
        RUBY

        config = Boto::Configuration.load(path, env_name: "test", env: { "ALLOWED" => "api.loja.com" })

        assert_equal %w[api.loja.com], config.plugin(:allowing).allow
      end
    end
  end
end
