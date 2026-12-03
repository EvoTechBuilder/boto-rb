# frozen_string_literal: true

require "test_helper"
require "support/configuration_helpers"

module Boto
  class ConfigurationPluginsDeclarationTest < Minitest::Test
    include ConfigurationHelpers

    def test_stores_env_name
      assert_equal "test", @config.env_name
    end

    def test_use_accepts_plugin_class_and_options
      @config.use ConfigurationTestPlugins::Allowing, allow: %w[api.loja.com]
      plugin = @config.plugin(:allowing)

      assert_kind_of ConfigurationTestPlugins::Allowing, plugin
      assert_equal %w[api.loja.com], plugin.allow
      assert_equal "test", plugin.env_name
    end

    def test_options_of_returns_the_declared_options_without_building
      @config.use ConfigurationTestPlugins::Allowing, allow: %w[api.loja.com]

      assert_equal({ allow: %w[api.loja.com] }, @config.options_of(:allowing))
      assert_nil @config.options_of(:missing)
    end

    def test_use_returns_self
      assert_same @config, @config.use(ConfigurationTestPlugins::Hosts)
    end

    def test_use_resolves_symbol_name_under_boto_plugins
      @config.use :test_echo

      assert_kind_of Boto::Plugins::TestEcho, @config.plugin(:test_echo)
    end

    def test_use_resolves_string_name
      @config.use "test_echo"

      assert_kind_of Boto::Plugins::TestEcho, @config.plugin(:test_echo)
    end

    def test_use_finds_plugin_file_on_load_path
      with_feature("lookup_probe", <<~RUBY) do
        module Boto::Plugins
          class LookupProbe < Boto::Plugin; end
        end
      RUBY
        @config.use :lookup_probe

        assert_kind_of Boto::Plugins::LookupProbe, @config.plugin(:lookup_probe)
      end
    end

    def test_load_error_from_plugin_dependency_propagates
      with_feature("lookup_broken", %(require "missing_dependency_xyz"\n)) do
        error = assert_raises(LoadError) { @config.use :lookup_broken }

        assert_equal "missing_dependency_xyz", error.path
      end
    end

    def test_duplicate_class_is_rejected
      @config.use ConfigurationTestPlugins::Hosts

      error = assert_raises(ArgumentError) { @config.use ConfigurationTestPlugins::Hosts }

      assert_equal "plugin :hosts already enabled", error.message
    end

    def test_duplicate_name_is_rejected
      @config.use :test_echo

      error = assert_raises(ArgumentError) { @config.use :test_echo }

      assert_equal "plugin :test_echo already enabled", error.message
    end

    def test_unknown_plugin_option_is_rejected
      @config.use ConfigurationTestPlugins::Allowing

      assert_raises(ArgumentError) { @config.plugins }
    end

    def test_plugins_keep_declaration_order
      @config.use ConfigurationTestPlugins::CustomThing
      @config.use ConfigurationTestPlugins::RateLimit
      @config.use ConfigurationTestPlugins::Other
      @config.use ConfigurationTestPlugins::Hosts

      assert_equal %i[custom_thing rate_limit other hosts], names(@config.plugins)
    end

    def test_plugins_list_is_frozen
      @config.use ConfigurationTestPlugins::Hosts

      assert_predicate @config.plugins, :frozen?
    end

    def test_global_and_endpoint_plugins_split_by_scope
      @config.use ConfigurationTestPlugins::RateLimit
      @config.use ConfigurationTestPlugins::Hosts

      assert_equal %i[hosts], names(@config.global_plugins)
      assert_equal %i[rate_limit], names(@config.endpoint_plugins)
    end

    def test_plugin_finds_by_name
      @config.use ConfigurationTestPlugins::Hosts

      assert_kind_of ConfigurationTestPlugins::Hosts, @config.plugin(:hosts)
      assert_kind_of ConfigurationTestPlugins::Hosts, @config.plugin("hosts")
      assert_nil @config.plugin(:cors)
    end

    def test_use_in_later_phase_merges_options_and_environment_wins
      with_phase(:app) { @config.use ConfigurationTestPlugins::Pooled, url: "general", pool: 10 }
      with_phase(:legacy_environment) { @config.use ConfigurationTestPlugins::Pooled, url: "development" }

      plugin = @config.plugin(:pooled)

      assert_equal "development", plugin.url
      assert_equal 10, plugin.pool
    end

    def test_use_in_later_phase_adds_new_plugin
      with_phase(:legacy_environment) { @config.use ConfigurationTestPlugins::Hosts }

      assert_kind_of ConfigurationTestPlugins::Hosts, @config.plugin(:hosts)
    end

    def test_duplicate_use_in_environment_phase_after_merge_is_rejected
      with_phase(:app) { @config.use ConfigurationTestPlugins::Pooled, url: "general" }
      with_phase(:legacy_environment) { @config.use ConfigurationTestPlugins::Pooled, url: "development" }

      error = assert_raises(ArgumentError) do
        with_phase(:legacy_environment) { @config.use ConfigurationTestPlugins::Pooled, url: "again" }
      end

      assert_equal "plugin :pooled already enabled", error.message
    end

    def test_duplicate_use_in_environment_phase_is_rejected
      error = assert_raises(ArgumentError) do
        with_phase(:legacy_environment) do
          @config.use ConfigurationTestPlugins::Hosts
          @config.use ConfigurationTestPlugins::Hosts
        end
      end

      assert_equal "plugin :hosts already enabled", error.message
    end
  end
end
