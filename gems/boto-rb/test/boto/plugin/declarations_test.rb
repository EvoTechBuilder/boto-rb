# frozen_string_literal: true

require "test_helper"

module Boto
  class Plugin
    class DeclarationsTest < Minitest::Test
      class Pooled < Boto::Plugin
        attr_reader :url

        private

        def configure(url: "default") = @url = url
      end

      class Hosts < Boto::Plugin; end

      # A plain Rack middleware: keeps the block's value so a test can check the block reached #new.
      class Tagger
        attr_reader :block_value

        def initialize(_app, *_args, **_options, &block)
          @block_value = block&.call
        end

        def call(_env) = [200, {}, []]
      end

      def setup
        @config = Boto::Configuration.new(env_name: "development", env: { "KEY" => "value" })
        @declarations = Declarations.new(@config)
      end

      def test_use_declares_the_plugin_and_returns_the_declarations
        assert_same @declarations, @declarations.use(Pooled, url: "loja")

        assert_equal "loja", @config.plugin(:pooled).url
      end

      def test_remove_drops_the_declared_plugin_and_returns_the_declarations
        @declarations.use(Hosts)

        assert_same @declarations, @declarations.remove(:hosts)
        assert_nil @config.plugin(:hosts)
      end

      def test_rack_declares_the_middleware_with_its_arguments_block_and_location
        line = __LINE__ + 1
        assert_same @declarations, @declarations.rack(Tagger, "a", mode: :on) { :block }

        rack = @config.plugins.first
        assert_equal Tagger, rack.middleware
        assert_equal ["a"], rack.args
        assert_equal({ mode: :on }, rack.options)
        assert_equal "#{__FILE__}:#{line}", rack.location
        assert_equal :block, rack.build(nil).block_value
      end

      def test_rack_rejects_a_value_that_is_not_a_class
        error = assert_raises(ArgumentError) { @declarations.rack("Tagger") }

        assert_equal 'plugin.rack expects a class, got "Tagger"', error.message
      end

      def test_remove_drops_a_rack_middleware_by_class
        @declarations.rack(Tagger, "a")

        assert_same @declarations, @declarations.remove(Tagger)
        assert_empty @config.plugins
      end

      def test_remove_of_an_undeclared_rack_class_names_the_class
        error = assert_raises(ArgumentError) { @declarations.remove(Tagger) }

        assert_equal "plugin.rack #{Tagger} is not declared", error.message
      end

      def test_env_and_env_name_are_the_config_values
        assert_equal "development", @declarations.env_name
        assert_equal "value", @declarations.env["KEY"]
      end
    end
  end
end
