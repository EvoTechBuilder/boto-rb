# frozen_string_literal: true

require "test_helper"

module Boto
  module OAuth2
    class AccessorsTest < Minitest::Test
      # Stands for the project app: it answers plugin(name) like Boto::App does.
      class FakeApp
        attr_reader :name

        def initialize(name:, plugin: nil)
          @name = name
          @plugin = plugin
        end

        def plugin(_name) = @plugin
      end

      class FakeOauth2Plugin
        def client(name)
          raise KeyError, "unknown #{name}" unless name == :estoque

          Struct.new(:token).new("token-of-estoque")
        end
      end

      # A class that includes the accessors the way an endpoint does.
      class FakeEndpoint
        include Accessors

        def self.project_app = FakeApp.new(name: "pedidos", plugin: FakeOauth2Plugin.new)

        def fetch = oauth2_token(:estoque)
      end

      def test_endpoint_gets_the_token_of_its_project_client
        assert_equal "token-of-estoque", FakeEndpoint.new.fetch
      end

      def test_project_without_the_plugin_raises_key_error
        app = FakeApp.new(name: "pedidos")

        error = assert_raises(KeyError) { Accessors.token(app, :estoque) }
        assert_includes error.message, "pedidos"
      end

      def test_unknown_client_name_raises_key_error
        app = FakeApp.new(name: "pedidos", plugin: FakeOauth2Plugin.new)

        assert_raises(KeyError) { Accessors.token(app, :faturamento) }
      end
    end
  end
end
