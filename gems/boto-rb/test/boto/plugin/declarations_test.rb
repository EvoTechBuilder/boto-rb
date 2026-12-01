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

      def setup
        @config = Boto::Configuration.new(env_name: "development", env: { "KEY" => "value" })
        @declarations = Declarations.new(@config)
      end

      def test_use_declares_the_plugin_and_returns_the_declarations
        assert_same @declarations, @declarations.use(Pooled, url: "loja")

        assert_equal "loja", @config.plugin(:pooled).url
      end

      def test_use_is_not_the_legacy_form
        @declarations.use(Pooled)

        refute @config.legacy_use?
      end

      def test_remove_drops_the_declared_plugin_and_returns_the_declarations
        @declarations.use(Hosts)

        assert_same @declarations, @declarations.remove(:hosts)
        assert_nil @config.plugin(:hosts)
      end

      def test_env_and_env_name_are_the_config_values
        assert_equal "development", @declarations.env_name
        assert_equal "value", @declarations.env["KEY"]
      end
    end
  end
end
