# frozen_string_literal: true

require "test_helper"
require "boto/oidc"

module Boto
  module Plugins
    class Oauth2ClientsTest < Minitest::Test
      SECRET = "client-secret-value"
      ISSUER = "https://sso.example.com"
      TOKEN_ENDPOINT = "https://tokens.example.com/token"
      CLIENT = { token_url: "https://sso.example.com/token", client_id: "pedidos", client_secret: SECRET,
                 scopes: %w[estoque:read] }.freeze

      def build(clients: { estoque: CLIENT }, env_name: "production")
        config = Boto::Configuration.new(env_name:).declare_plugin(:oauth2_clients, clients:)
        config.plugins.first
      end

      # Stands in for the discovery, which needs the network; the plugin only reads its token endpoint.
      def discovery_document(token_endpoint: TOKEN_ENDPOINT)
        Boto::Oidc::Discovery::Document.new(issuer: ISSUER, authorization_endpoint: "#{ISSUER}/authorize",
                                            token_endpoint:, jwks_uri: "#{ISSUER}/jwks", userinfo_endpoint: nil,
                                            end_session_endpoint: nil, revocation_endpoint: nil,
                                            token_auth_methods: nil, id_token_algorithms: nil, iss_parameter: nil)
      end

      # Records the issuer the discovery was asked for, and the host of every HttpClient the plugin builds.
      def start_with_discovery(plugin, hosts:, issuers:)
        document = discovery_document
        discovery = Struct.new(:document).new(document)
        original_client = Boto::OAuth2::HttpClient.method(:new)
        record_host = lambda do |**options|
          hosts << options.fetch(:hosts)
          original_client.call(**options)
        end
        record_issuer = lambda do |**options|
          issuers << options.fetch(:issuer)
          discovery
        end
        replacing(Boto::Oidc::Discovery, :new, record_issuer) do
          replacing(Boto::OAuth2::HttpClient, :new, record_host) { plugin.start }
        end
      end

      # Swaps a class method for the block, then restores it, even when the block raises.
      def replacing(owner, name, replacement)
        original = owner.method(name)
        owner.define_singleton_method(name) { |*args, **options, &block| replacement.call(*args, **options, &block) }
        yield
      ensure
        owner.define_singleton_method(name, original)
      end

      def test_plugin_is_found_by_its_name
        assert_equal Oauth2Clients, Boto::Configuration::PluginLookup.resolve(:oauth2_clients)
      end

      def test_client_is_built_at_start_and_serves_the_token
        plugin = build
        plugin.start

        assert_kind_of Boto::OAuth2::Client, plugin.client(:estoque)
      end

      def test_client_secret_jwt_is_accepted_as_token_auth
        secret = "x" * 32
        plugin = build(clients: { estoque: CLIENT.merge(token_auth: :client_secret_jwt, client_secret: secret) })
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

      def test_issuer_needs_the_boto_rb_oidc_gem
        error = replacing(Oauth2Clients, :oidc_available?, ->(*) { false }) do
          assert_raises(ArgumentError) { build(clients: { estoque: CLIENT.except(:token_url).merge(issuer: ISSUER) }) }
        end

        assert_includes error.message, "boto-rb-oidc"
      end

      def test_issuer_and_token_url_cannot_both_be_set
        error = assert_raises(ArgumentError) { build(clients: { estoque: CLIENT.merge(issuer: ISSUER) }) }

        assert_includes error.message, "not both"
      end

      def test_issuer_takes_the_token_endpoint_from_the_discovery
        plugin = build(clients: { estoque: CLIENT.except(:token_url).merge(issuer: ISSUER) })
        hosts = []
        issuers = []
        start_with_discovery(plugin, hosts:, issuers:)

        assert_kind_of Boto::OAuth2::Client, plugin.client(:estoque)
        assert_equal [ISSUER], issuers
        assert_equal [["sso.example.com"], ["tokens.example.com"]], hosts
      end

      def test_client_needs_issuer_or_token_url_and_client_id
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
