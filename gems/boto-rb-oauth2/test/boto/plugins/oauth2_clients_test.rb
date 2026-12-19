# frozen_string_literal: true

require "test_helper"

module Boto
  module Plugins
    class Oauth2ClientsTest < Minitest::Test
      SECRET = "client-secret-value"
      CLIENT = { token_url: "https://sso.example.com/token", client_id: "pedidos", client_secret: SECRET,
                 scopes: %w[estoque:read] }.freeze

      def build(clients: { estoque: CLIENT }, env_name: "production")
        config = Boto::Configuration.new(env_name:).declare_plugin(:oauth2_clients, clients:)
        config.plugins.first
      end

      def test_plugin_is_found_by_its_name
        assert_equal Oauth2Clients, Boto::Configuration::PluginLookup.resolve(:oauth2_clients)
      end

      def test_client_is_built_at_start_and_serves_the_token
        plugin = build
        plugin.start

        assert_kind_of Boto::OAuth2::Client, plugin.client(:estoque)
      end

      def test_plugin_is_not_in_the_request_stack
        refute_predicate build, :handles_requests?
      end

      def test_unknown_name_raises_key_error_with_the_declared_names
        plugin = build
        plugin.start

        error = assert_raises(KeyError) { plugin.client(:faturamento) }
        assert_includes error.message, ":estoque"
      end

      def test_secret_lambda_is_read_at_start_not_at_boot
        reads = 0
        secret = lambda do
          reads += 1
          SECRET
        end
        plugin = build(clients: { estoque: CLIENT.merge(client_secret: secret) })

        assert_equal 0, reads
        plugin.start
        assert_equal 1, reads
      end

      def test_inspect_hides_the_secret
        plugin = build
        plugin.start

        refute_includes plugin.inspect, SECRET
        refute_includes plugin.client(:estoque).inspect, SECRET
      end

      def test_issuer_is_refused_until_boto_rb_oidc_arrives
        error = assert_raises(ArgumentError) do
          build(clients: { estoque: CLIENT.except(:token_url).merge(issuer: "https://sso.example.com") })
        end

        assert_includes error.message, "boto-rb-oidc"
      end

      def test_client_needs_token_url_and_client_id
        assert_raises(ArgumentError) { build(clients: { estoque: CLIENT.except(:token_url) }) }
        assert_raises(ArgumentError) { build(clients: { estoque: CLIENT.except(:client_id) }) }
      end

      def test_unknown_client_option_is_refused
        error = assert_raises(ArgumentError) { build(clients: { estoque: CLIENT.merge(tokn_url: "x") }) }

        assert_includes error.message, "tokn_url"
      end
    end
  end
end
