# frozen_string_literal: true

require "uri"

module Boto
  module Plugins
    # The clients of the services a project calls with client credentials: plugin.use :oauth2_clients, clients: { ... }.
    # Each client is built at start, in each worker, so its secret is read there; oauth2_token(name) gives its token.
    # issuer: takes the token endpoint from the discovery (boto-rb-oidc); token_url: needs no discovery.
    class Oauth2Clients < Boto::Plugin
      CLIENT_OPTIONS = %i[issuer token_url client_id client_secret private_key private_key_id token_auth scopes params
                          refresh_before timeout max_response_size allow_http].freeze
      HTTP_OPTIONS = %i[timeout max_response_size allow_http].freeze
      ENDPOINT_REQUIRED = "oauth2 client %<name>s: issuer or token_url is required"
      ENDPOINT_BOTH = "oauth2 client %<name>s: give issuer or token_url, not both"
      OIDC_MISSING = "oauth2 client %<name>s: issuer needs the boto-rb-oidc gem; declare token_url instead"
      UNKNOWN_CLIENT_MESSAGE = "unknown oauth2 client %<name>s, declared: %<declared>s"

      # Tests stub this to reach the refusal; the plugin itself only asks whether the discovery class is loaded.
      def self.oidc_available? = defined?(Boto::Oidc::Discovery) == "constant"

      def start
        @clients = @declared.to_h { |name, options| [name, build_client(options)] }.freeze
      end

      def client(name)
        @clients.fetch(name) { raise KeyError, unknown_client_message(name) }
      end

      def inspect = "#<#{self.class} clients=#{@declared.keys.inspect}>"

      private

      def configure(clients: {})
        @declared = clients.to_h { |name, options| [name.to_sym, validate(name, options)] }.freeze
      end

      def validate(name, options)
        options = options.to_h.transform_keys(&:to_sym)
        check_endpoint!(name, options)
        raise ArgumentError, "oauth2 client #{name}: client_id is required" unless options.key?(:client_id)

        unknown = options.keys - CLIENT_OPTIONS
        raise ArgumentError, "oauth2 client #{name}: unknown option #{unknown.join(', ')}" unless unknown.empty?

        options.freeze
      end

      def check_endpoint!(name, options)
        if options.key?(:issuer)
          raise ArgumentError, format(OIDC_MISSING, name:) unless self.class.oidc_available?
          raise ArgumentError, format(ENDPOINT_BOTH, name:) if options.key?(:token_url)
        else
          raise ArgumentError, format(ENDPOINT_REQUIRED, name:) unless options.key?(:token_url)
        end
      end

      def unknown_client_message(name)
        format(UNKNOWN_CLIENT_MESSAGE, name: name.inspect, declared: @declared.keys.inspect)
      end

      def build_client(options)
        token_url = token_url_for(options)
        http = Boto::OAuth2::HttpClient.new(hosts: [URI(token_url).host], env_name:, **options.slice(*HTTP_OPTIONS))
        token_request = build_token_request(options, token_url, http)
        Boto::OAuth2::Client.new(token_request:, scopes: options.fetch(:scopes, []),
                                 refresh_before: options.fetch(:refresh_before, Boto::OAuth2::Client::DEFAULT_REFRESH_BEFORE))
      end

      # Read at start, like the secrets; a token_url is used as given, with no discovery.
      def token_url_for(options)
        return options.fetch(:token_url) unless options.key?(:issuer)

        issuer = options.fetch(:issuer)
        Boto::Oidc::Discovery.new(issuer:, http: discovery_http(issuer, options),
                                  allow_http: options[:allow_http] == true).document.token_endpoint
      end

      def discovery_http(issuer, options)
        Boto::OAuth2::HttpClient.new(hosts: [URI(issuer).host], env_name:, **options.slice(*HTTP_OPTIONS))
      end

      def build_token_request(options, token_url, http)
        Boto::OAuth2::TokenRequest.new(
          client_id: options.fetch(:client_id), token_url:, http:,
          client_secret: resolve(options[:client_secret]), private_key: resolve(options[:private_key]),
          private_key_id: options[:private_key_id], token_auth: options.fetch(:token_auth, Boto::OAuth2::TokenRequest::DEFAULT_TOKEN_AUTH),
          token_params: options.fetch(:params, {})
        )
      end

      # A secret may be a lambda, so it stays out of the config file; it is read here, at start.
      def resolve(value) = value.respond_to?(:call) ? value.call : value
    end
  end
end
