# frozen_string_literal: true

require "test_helper"
require "support/configuration_helpers"

module Boto
  class ConfigurationPluginsBuildTest < Minitest::Test
    include ConfigurationHelpers

    def test_remove_drops_declared_plugin
      @config.use ConfigurationTestPlugins::Hosts

      assert_same @config, @config.remove(:hosts)
      assert_nil @config.plugin(:hosts)
    end

    def test_remove_of_undeclared_plugin_is_rejected
      error = assert_raises(ArgumentError) { @config.remove(:no_such_plugin) }

      assert_equal "plugin :no_such_plugin is not enabled", error.message
    end

    def test_remove_then_use_in_later_phase_starts_fresh
      @config.use ConfigurationTestPlugins::Pooled, url: "general", pool: 10
      with_phase(:legacy_environment) do
        @config.remove(:pooled)
        @config.use ConfigurationTestPlugins::Pooled, url: "development"
      end

      plugin = @config.plugin(:pooled)

      assert_equal "development", plugin.url
      assert_equal 1, plugin.pool
    end

    def test_plugin_is_built_once_with_merged_options
      log = []
      @config.use ConfigurationTestPlugins::Counting, log: log
      @config.plugins
      @config.plugin(:counting)
      @config.plugins

      assert_equal 1, log.size
    end

    def test_overridden_option_lambda_is_not_called
      with_phase(:app) { @config.use ConfigurationTestPlugins::Resolving, value: -> { raise "general lambda ran" } }
      with_phase(:legacy_environment) { @config.use ConfigurationTestPlugins::Resolving, value: -> { "development" } }

      assert_equal "development", @config.plugin(:resolving).value
    end

    def test_redeclared_plugin_keeps_its_position_after_merge
      @config.use ConfigurationTestPlugins::CustomThing
      @config.use ConfigurationTestPlugins::RateLimit
      @config.use ConfigurationTestPlugins::Other
      with_phase(:legacy_environment) do
        @config.use ConfigurationTestPlugins::Hosts
        @config.use ConfigurationTestPlugins::RateLimit
      end

      assert_equal %i[custom_thing rate_limit other hosts], names(@config.plugins)
    end

    def test_use_after_build_is_rejected
      @config.use ConfigurationTestPlugins::Hosts
      @config.plugins

      error = assert_raises(ArgumentError) { @config.use ConfigurationTestPlugins::Other }

      assert_equal "configuration is already built", error.message
    end

    def test_remove_after_build_is_rejected
      @config.use ConfigurationTestPlugins::Hosts
      @config.plugins

      error = assert_raises(ArgumentError) { @config.remove(:hosts) }

      assert_equal "configuration is already built", error.message
    end

    def test_build_only_builds_just_the_named_plugin
      @config.use(ConfigurationTestPlugins::Resolving, value: -> { raise "other secrets must not be read" })
      log = []
      @config.use(ConfigurationTestPlugins::Counting, log: log)

      assert_instance_of ConfigurationTestPlugins::Counting, @config.build_only(:counting)
      assert_equal 1, log.size
      assert_nil @config.build_only(:missing)
    end

    def test_plugin_classes_lists_declarations_without_building_them
      @config.use(ConfigurationTestPlugins::Resolving, value: -> { raise "secrets must not be read" })
      log = []
      @config.use(ConfigurationTestPlugins::Counting, log: log)

      assert_equal [ConfigurationTestPlugins::Resolving, ConfigurationTestPlugins::Counting], @config.plugin_classes
      assert_empty log
    end
  end
end
