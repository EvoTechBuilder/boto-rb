# frozen_string_literal: true

require "test_helper"
require "support/configuration_helpers"

module Boto
  class ConfigurationFilesTest < Minitest::Test
    include ConfigurationHelpers

    def test_load_evaluates_app_then_plugins_file
      Dir.mktmpdir do |dir|
        app = write_app(dir, <<~RUBY)
          Boto::Plugin.configure do |plugin|
            plugin.use ConfigurationTestPlugins::Pooled, url: "general", pool: 4
            plugin.use ConfigurationTestPlugins::Allowing, allow: %w[api.loja.com]
          end
        RUBY
        plugins = write_file(dir, "plugins.rb", <<~RUBY)
          Boto::Plugin.configure do |plugin|
            plugin.use ConfigurationTestPlugins::Pooled, url: "development"
          end
        RUBY

        config = Boto::Configuration.load([app, plugins], env_name: "development")

        assert_equal "development", config.plugin(:pooled).url
        assert_equal 4, config.plugin(:pooled).pool
        assert_equal %w[api.loja.com], config.plugin(:allowing).allow
      end
    end

    def test_load_skips_missing_environment_file
      Dir.mktmpdir do |dir|
        app = write_app(dir, HOSTS_PLUGINS_FILE)
        missing = File.join(dir, "environments", "production.rb")

        config = Boto::Configuration.load([app, missing], env_name: "production")

        assert_kind_of ConfigurationTestPlugins::Hosts, config.plugin(:hosts)
      end
    end

    def test_load_rejects_more_than_four_files
      error = assert_raises(ArgumentError) do
        Boto::Configuration.load(%w[a.rb b.rb c.rb d.rb e.rb], env_name: "test")
      end

      assert_equal "expected at most 4 config files", error.message
    end

    def test_plugins_file_declares_plugins_and_environment_plugins_file_merges_them
      Dir.mktmpdir do |dir|
        write_config(dir, "plugins.rb", <<~RUBY)
          Boto::Plugin.configure do |plugin|
            plugin.use ConfigurationTestPlugins::Hosts
            plugin.use ConfigurationTestPlugins::Pooled, url: "general", pool: 4
            plugin.use ConfigurationTestPlugins::Allowing, allow: %w[api.loja.com]
          end
        RUBY
        write_config(dir, "environments/development/plugins.rb", <<~RUBY)
          Boto::Plugin.configure { |plugin| plugin.use ConfigurationTestPlugins::Pooled, url: "development" }
        RUBY

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")

        expected = [ConfigurationTestPlugins::Hosts, ConfigurationTestPlugins::Pooled,
                    ConfigurationTestPlugins::Allowing]
        assert_equal expected, config.plugins.map(&:class)
        assert_equal ["development", 4], [config.plugin(:pooled).url, config.plugin(:pooled).pool]
      end
    end

    def test_environment_plugins_file_adds_at_the_end_and_removes
      Dir.mktmpdir do |dir|
        write_config(dir, "plugins.rb", HOSTS_PLUGINS_FILE)
        write_config(dir, "environments/development/plugins.rb", <<~RUBY)
          Boto::Plugin.configure do |plugin|
            plugin.use ConfigurationTestPlugins::Other
            plugin.remove :hosts
          end
        RUBY

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")

        assert_equal [ConfigurationTestPlugins::Other], config.plugins.map(&:class)
      end
    end

    def test_only_plugins_file_loads_and_skips_the_missing_files
      Dir.mktmpdir do |dir|
        write_config(dir, "plugins.rb", HOSTS_PLUGINS_FILE)

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")

        assert_kind_of ConfigurationTestPlugins::Hosts, config.plugin(:hosts)
      end
    end

    def test_duplicate_plugin_in_the_same_plugins_file_is_rejected
      Dir.mktmpdir do |dir|
        write_config(dir, "plugins.rb", <<~RUBY)
          Boto::Plugin.configure do |plugin|
            plugin.use ConfigurationTestPlugins::Hosts
            plugin.use ConfigurationTestPlugins::Hosts
          end
        RUBY

        error = assert_raises(ArgumentError) { Boto::Configuration.load(config_paths(dir), env_name: "development") }

        assert_equal "plugin :hosts already enabled", error.message
      end
    end

    # A plain Rack middleware named in the config files as Boto::ConfigurationFilesTest::Tagger.
    class Tagger
      def initialize(_app, *_args, **_options, &block)
        block&.call
      end

      def call(_env) = [200, {}, []]
    end

    def test_environment_rack_replaces_the_declaration_and_keeps_its_position
      Dir.mktmpdir do |dir|
        write_config(dir, "plugins.rb", <<~RUBY)
          Boto::Plugin.configure do |plugin|
            plugin.use ConfigurationTestPlugins::Hosts
            plugin.rack Boto::ConfigurationFilesTest::Tagger, "general", mode: :on
            plugin.use ConfigurationTestPlugins::Other
          end
        RUBY
        write_config(dir, "environments/development/plugins.rb", <<~RUBY)
          Boto::Plugin.configure { |plugin| plugin.rack Boto::ConfigurationFilesTest::Tagger, "development" }
        RUBY

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")
        rack = config.plugins[1]

        assert_equal %i[hosts rack_middleware other], names(config.plugins)
        assert_equal [["development"], {}], [rack.args, rack.options]
      end
    end

    def test_environment_only_rack_is_added_at_the_end
      Dir.mktmpdir do |dir|
        write_config(dir, "plugins.rb", HOSTS_PLUGINS_FILE)
        write_config(dir, "environments/development/plugins.rb", <<~RUBY)
          Boto::Plugin.configure { |plugin| plugin.rack Boto::ConfigurationFilesTest::Tagger, "development" }
        RUBY

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")

        assert_equal %i[hosts rack_middleware], names(config.plugins)
      end
    end

    def test_environment_remove_drops_a_rack_middleware_declared_by_class
      Dir.mktmpdir do |dir|
        write_config(dir, "plugins.rb", <<~RUBY)
          Boto::Plugin.configure do |plugin|
            plugin.use ConfigurationTestPlugins::Hosts
            plugin.rack Boto::ConfigurationFilesTest::Tagger, "general"
          end
        RUBY
        write_config(dir, "environments/development/plugins.rb", <<~RUBY)
          Boto::Plugin.configure { |plugin| plugin.remove Boto::ConfigurationFilesTest::Tagger }
        RUBY

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")

        assert_equal %i[hosts], names(config.plugins)
      end
    end

    def test_rack_class_twice_in_the_same_file_is_rejected_with_file_and_line
      Dir.mktmpdir do |dir|
        plugins = write_config(dir, "plugins.rb", <<~RUBY)
          Boto::Plugin.configure do |plugin|
            plugin.rack Boto::ConfigurationFilesTest::Tagger, "a"
            plugin.rack Boto::ConfigurationFilesTest::Tagger, "b"
          end
        RUBY

        error = assert_raises(ArgumentError) { Boto::Configuration.load(config_paths(dir), env_name: "development") }

        assert_equal "plugin.rack Boto::ConfigurationFilesTest::Tagger already declared (#{plugins}:3)", error.message
      end
    end

    def test_environment_app_file_overrides_the_app_file
      Dir.mktmpdir do |dir|
        write_config(dir, "app.rb", "Boto.configure { |app| app.uploads max_size: 1_000 }\n")
        write_config(dir, "environments/development/app.rb", "Boto.configure { |app| app.uploads max_size: 2_000 }\n")

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")

        assert_equal 2_000, config.upload_max_size
      end
    end

    def test_app_use_in_a_config_file_is_removed_and_names_the_line
      Dir.mktmpdir do |dir|
        app = write_config(dir, "config/app.rb", "Boto.configure { |app| app.use ConfigurationTestPlugins::Hosts }\n")

        error = assert_raises(Boto::Configuration::RemovedError) do
          Boto::Configuration.load([app], env_name: "development", project_dir: dir)
        end

        assert_includes error.message, "app.use was removed in 1.0 (#{app}:1)"
        assert_includes error.message, "config/plugins.rb"
        assert_includes error.message, "plugin.use ConfigurationTestPlugins::Hosts"
      end
    end

    def test_app_use_outside_a_config_file_is_removed_too
      config = Boto::Configuration.new(env_name: "test")

      error = assert_raises(Boto::Configuration::RemovedError) { config.use ConfigurationTestPlugins::Hosts }

      assert_includes error.message, "app.use was removed in 1.0"
      refute config.declared?(:hosts)
    end

    def test_declare_plugin_is_the_programmatic_form
      config = Boto::Configuration.new(env_name: "test")

      assert_same config, config.declare_plugin(ConfigurationTestPlugins::Hosts)
      assert config.declared?(:hosts)
    end
  end
end
