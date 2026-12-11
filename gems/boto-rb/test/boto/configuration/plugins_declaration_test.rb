# frozen_string_literal: true

require "test_helper"
require "support/configuration_helpers"

module Boto
  class ConfigurationPluginsDeclarationTest < Minitest::Test
    include ConfigurationHelpers

    # A plain Rack middleware: keeps the block's value so a test can check the block reached #new.
    class Tagger
      attr_reader :block_value

      def initialize(_app, *_args, **_options, &block)
        @block_value = block&.call
      end

      def call(_env) = [200, {}, []]
    end

    def test_stores_env_name
      assert_equal "test", @config.env_name
    end

    def test_declare_plugin_accepts_plugin_class_and_options
      @config.declare_plugin ConfigurationTestPlugins::Allowing, allow: %w[api.loja.com]
      plugin = @config.plugin(:allowing)

      assert_kind_of ConfigurationTestPlugins::Allowing, plugin
      assert_equal %w[api.loja.com], plugin.allow
      assert_equal "test", plugin.env_name
    end

    def test_options_of_returns_the_declared_options_without_building
      @config.declare_plugin ConfigurationTestPlugins::Allowing, allow: %w[api.loja.com]

      assert_equal({ allow: %w[api.loja.com] }, @config.options_of(:allowing))
      assert_nil @config.options_of(:missing)
    end

    def test_declare_plugin_returns_self
      assert_same @config, @config.declare_plugin(ConfigurationTestPlugins::Hosts)
    end

    def test_declare_plugin_resolves_symbol_name_under_boto_plugins
      @config.declare_plugin :test_echo

      assert_kind_of Boto::Plugins::TestEcho, @config.plugin(:test_echo)
    end

    def test_declare_plugin_resolves_string_name
      @config.declare_plugin "test_echo"

      assert_kind_of Boto::Plugins::TestEcho, @config.plugin(:test_echo)
    end

    def test_declare_plugin_finds_plugin_file_on_load_path
      with_feature("lookup_probe", <<~RUBY) do
        module Boto::Plugins
          class LookupProbe < Boto::Plugin; end
        end
      RUBY
        @config.declare_plugin :lookup_probe

        assert_kind_of Boto::Plugins::LookupProbe, @config.plugin(:lookup_probe)
      end
    end

    def test_load_error_from_plugin_dependency_propagates
      with_feature("lookup_broken", %(require "missing_dependency_xyz"\n)) do
        error = assert_raises(LoadError) { @config.declare_plugin :lookup_broken }

        assert_equal "missing_dependency_xyz", error.path
      end
    end

    def test_duplicate_class_is_rejected
      @config.declare_plugin ConfigurationTestPlugins::Hosts

      error = assert_raises(ArgumentError) { @config.declare_plugin ConfigurationTestPlugins::Hosts }

      assert_equal "plugin :hosts already enabled", error.message
    end

    def test_duplicate_name_is_rejected
      @config.declare_plugin :test_echo

      error = assert_raises(ArgumentError) { @config.declare_plugin :test_echo }

      assert_equal "plugin :test_echo already enabled", error.message
    end

    def test_unknown_plugin_option_is_rejected
      @config.declare_plugin ConfigurationTestPlugins::Allowing

      assert_raises(ArgumentError) { @config.plugins }
    end

    def test_plugins_keep_declaration_order
      @config.declare_plugin ConfigurationTestPlugins::CustomThing
      @config.declare_plugin ConfigurationTestPlugins::RateLimit
      @config.declare_plugin ConfigurationTestPlugins::Other
      @config.declare_plugin ConfigurationTestPlugins::Hosts

      assert_equal %i[custom_thing rate_limit other hosts], names(@config.plugins)
    end

    def test_rack_middleware_keeps_its_position_between_plugins_and_builds_with_its_data
      @config.declare_plugin ConfigurationTestPlugins::Hosts
      Boto::Plugin::Declarations.new(@config).rack(Tagger, "a", mode: :on) { :block }
      @config.declare_plugin ConfigurationTestPlugins::Other

      assert_equal %i[hosts rack_middleware other], names(@config.plugins)
      rack = @config.plugins[1]
      assert_equal [Tagger, ["a"], { mode: :on }], [rack.middleware, rack.args, rack.options]
      assert_equal :block, rack.build(nil).block_value
    end

    def test_plugins_list_is_frozen
      @config.declare_plugin ConfigurationTestPlugins::Hosts

      assert_predicate @config.plugins, :frozen?
    end

    def test_global_and_endpoint_plugins_split_by_scope
      @config.declare_plugin ConfigurationTestPlugins::RateLimit
      @config.declare_plugin ConfigurationTestPlugins::Hosts

      assert_equal %i[hosts], names(@config.global_plugins)
      assert_equal %i[rate_limit], names(@config.endpoint_plugins)
    end

    def test_plugin_finds_by_name
      @config.declare_plugin ConfigurationTestPlugins::Hosts

      assert_kind_of ConfigurationTestPlugins::Hosts, @config.plugin(:hosts)
      assert_kind_of ConfigurationTestPlugins::Hosts, @config.plugin("hosts")
      assert_nil @config.plugin(:cors)
    end

    def test_declare_plugin_in_later_phase_merges_options_and_environment_wins
      with_phase(:app) { @config.declare_plugin ConfigurationTestPlugins::Pooled, url: "general", pool: 10 }
      with_phase(:environment_app) { @config.declare_plugin ConfigurationTestPlugins::Pooled, url: "development" }

      plugin = @config.plugin(:pooled)

      assert_equal "development", plugin.url
      assert_equal 10, plugin.pool
    end

    def test_declare_plugin_in_later_phase_adds_new_plugin
      with_phase(:environment_app) { @config.declare_plugin ConfigurationTestPlugins::Hosts }

      assert_kind_of ConfigurationTestPlugins::Hosts, @config.plugin(:hosts)
    end

    def test_duplicate_plugin_in_environment_phase_after_merge_is_rejected
      with_phase(:app) { @config.declare_plugin ConfigurationTestPlugins::Pooled, url: "general" }
      with_phase(:environment_app) { @config.declare_plugin ConfigurationTestPlugins::Pooled, url: "development" }

      error = assert_raises(ArgumentError) do
        with_phase(:environment_app) { @config.declare_plugin ConfigurationTestPlugins::Pooled, url: "again" }
      end

      assert_equal "plugin :pooled already enabled", error.message
    end

    def test_duplicate_plugin_in_environment_phase_is_rejected
      error = assert_raises(ArgumentError) do
        with_phase(:environment_app) do
          @config.declare_plugin ConfigurationTestPlugins::Hosts
          @config.declare_plugin ConfigurationTestPlugins::Hosts
        end
      end

      assert_equal "plugin :hosts already enabled", error.message
    end
  end
end
