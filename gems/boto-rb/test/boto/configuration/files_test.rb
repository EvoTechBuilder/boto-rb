# frozen_string_literal: true

require "test_helper"
require "support/configuration_helpers"

module Boto
  class ConfigurationFilesTest < Minitest::Test
    include ConfigurationHelpers

    def test_load_evaluates_app_then_environment_file
      Dir.mktmpdir do |dir|
        app = write_app(dir, <<~RUBY)
          Boto.configure do |app|
            app.use ConfigurationTestPlugins::Pooled, url: "general", pool: 4
            app.use ConfigurationTestPlugins::Allowing, allow: %w[api.loja.com]
          end
        RUBY
        environment = write_file(dir, "development.rb", <<~RUBY)
          Boto.configure do |app|
            app.use ConfigurationTestPlugins::Pooled, url: "development"
          end
        RUBY

        config = Boto::Configuration.load([app, environment], env_name: "development")

        assert_equal "development", config.plugin(:pooled).url
        assert_equal 4, config.plugin(:pooled).pool
        assert_equal %w[api.loja.com], config.plugin(:allowing).allow
      end
    end

    def test_load_skips_missing_environment_file
      Dir.mktmpdir do |dir|
        app = write_app(dir, "Boto.configure { |app| app.use ConfigurationTestPlugins::Hosts }\n")
        missing = File.join(dir, "environments", "production.rb")

        config = Boto::Configuration.load([app, missing], env_name: "production")

        assert_kind_of ConfigurationTestPlugins::Hosts, config.plugin(:hosts)
      end
    end

    def test_load_rejects_more_than_five_files
      error = assert_raises(ArgumentError) do
        Boto::Configuration.load(%w[a.rb b.rb c.rb d.rb e.rb f.rb], env_name: "test")
      end

      assert_equal "expected at most 5 config files", error.message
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

    def test_environment_app_file_overrides_the_app_file
      Dir.mktmpdir do |dir|
        write_config(dir, "app.rb", "Boto.configure { |app| app.uploads max_size: 1_000 }\n")
        write_config(dir, "environments/development/app.rb", "Boto.configure { |app| app.uploads max_size: 2_000 }\n")

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")

        assert_equal 2_000, config.upload_max_size
      end
    end

    def test_legacy_flags_report_the_old_forms
      Dir.mktmpdir do |dir|
        write_config(dir, "app.rb", "Boto.configure { |app| app.use ConfigurationTestPlugins::Hosts }\n")
        write_config(dir, "environments/development.rb", "Boto.configure { |_app| }\n")

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")

        assert config.legacy_use?
        assert config.legacy_environment_file?
      end
    end

    def test_new_forms_do_not_report_legacy_flags
      Dir.mktmpdir do |dir|
        write_config(dir, "plugins.rb", HOSTS_PLUGINS_FILE)
        write_config(dir, "environments/development/app.rb", "Boto.configure { |_app| }\n")

        config = Boto::Configuration.load(config_paths(dir), env_name: "development")

        refute config.legacy_use?
        refute config.legacy_environment_file?
      end
    end

    def test_use_outside_a_config_file_is_not_legacy
      config = Boto::Configuration.new(env_name: "test")

      config.use ConfigurationTestPlugins::Hosts

      refute config.legacy_use?
    end
  end
end
