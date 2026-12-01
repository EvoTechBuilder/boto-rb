# frozen_string_literal: true

require "test_helper"

module PluginTestPlugins
  class Hosts < Boto::Plugin; end
  class RateLimit < Boto::Plugin; end
  class CustomThing < Boto::Plugin; end
  class HTTPCache < Boto::Plugin; end

  class Tagger < Boto::Plugin
    scope :global

    def call(env, app)
      env[:tag] = @tag
      app.call(env)
    end

    private

    def configure(tag:)
      @tag = tag
    end
  end
end

module Boto
  class PluginTest < Minitest::Test
    def test_default_scope_is_endpoint
      assert_equal :endpoint, PluginTestPlugins::Hosts.scope
    end

    def test_declared_scope_is_read_back
      assert_equal :global, PluginTestPlugins::Tagger.scope
    end

    def test_scope_rejects_unknown_value
      error = assert_raises(ArgumentError) { Class.new(Boto::Plugin) { scope :nowhere } }

      assert_match(/nowhere/, error.message)
    end

    def test_plugin_name_is_snake_case_of_last_segment
      assert_equal :rate_limit, PluginTestPlugins::RateLimit.plugin_name
      assert_equal :custom_thing, PluginTestPlugins::CustomThing.plugin_name
    end

    def test_plugin_name_handles_acronyms
      assert_equal :http_cache, PluginTestPlugins::HTTPCache.plugin_name
    end

    def test_env_name_is_kept
      assert_equal "production", PluginTestPlugins::Hosts.new(env_name: "production").env_name
    end

    def test_development_predicate
      assert_predicate PluginTestPlugins::Hosts.new(env_name: "development"), :development?
      refute_predicate PluginTestPlugins::Hosts.new(env_name: "production"), :development?
    end

    def test_base_plugin_rejects_any_option
      assert_raises(ArgumentError) { PluginTestPlugins::Hosts.new(env_name: "test", allow: []) }
    end

    def test_subclass_receives_options_in_configure
      tagger = PluginTestPlugins::Tagger.new(env_name: "test", tag: "x")
      env = {}
      tagger.call(env, ->(inner_env) { inner_env })

      assert_equal "x", env[:tag]
    end

    def test_subclass_requires_its_options
      assert_raises(ArgumentError) { PluginTestPlugins::Tagger.new(env_name: "test") }
    end

    def test_base_call_is_not_implemented
      assert_raises(NotImplementedError) { PluginTestPlugins::Hosts.new(env_name: "test").call({}, nil) }
    end

    def test_configure_outside_boot_raises
      assert_raises(Boto::Configuration::OutsideBootError) { Boto::Plugin.configure { |_plugin| } }
    end

    def test_configure_yields_the_env_of_the_project_being_booted_and_returns_its_config
      config = Boto::Configuration.new(env_name: "development", env: { "GREETING" => "oi" })

      returned = with_configuration(config) do
        Boto::Plugin.configure do |plugin|
          assert_equal ["development", "oi"], [plugin.env_name, plugin.env["GREETING"]]
          plugin.use PluginTestPlugins::Hosts
        end
      end

      assert_same config, returned
      assert_kind_of PluginTestPlugins::Hosts, config.plugin(:hosts)
    end

    private

    def with_configuration(config)
      previous = Thread.current[Boto::Configuration::CURRENT_KEY]
      Thread.current[Boto::Configuration::CURRENT_KEY] = config
      yield
    ensure
      Thread.current[Boto::Configuration::CURRENT_KEY] = previous
    end
  end
end
