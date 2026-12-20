# frozen_string_literal: true

require "uri"

module Boto
  module Oidc
    # The options of one OIDC provider, checked at boot and frozen. load! runs at start: it resolves the secrets, reads
    # the discovery document and builds the objects that check each login. A provider declared with oauth2: is a plain
    # OAuth 2.0 provider, so .build hands it to Boto::OAuth2::ProviderConfig.
    class ProviderConfig
      include Checks
      include Announced

      Loaded = Data.define(:authorization, :token_request, :revocation, :key_set, :id_token, :claim_map, :issuer_check,
                           :document, :token_auth, :algorithms, :require_iss_param)

      # session_key is the session key where the pending login (state, PKCE verifier) of this provider waits for its
      # callback; the plugin gives each provider its own, so a login in progress leaves the signed-in one alone.
      def self.build(provider:, options:, default_redirect_uri: nil, env_name: nil,
                     session_key: OAuth2::Authorization::DEFAULT_SESSION_KEY,
                     return_to_default: OAuth2::Authorization::DEFAULT_RETURN_TO)
        raw = options.to_h.transform_keys(&:to_sym)
        klass = raw.key?(:oauth2) ? OAuth2::ProviderConfig : self
        klass.new(provider:, options: raw, default_redirect_uri:, env_name:, session_key:, return_to_default:)
      end

      def initialize(provider:, options:, default_redirect_uri: nil, env_name: nil,
                     session_key: OAuth2::Authorization::DEFAULT_SESSION_KEY,
                     return_to_default: OAuth2::Authorization::DEFAULT_RETURN_TO)
        @provider = provider.to_s.freeze
        @env_name = env_name&.to_s
        @session_key = session_key.to_s.freeze
        @return_to_default = return_to_default
        raw = options.to_h.transform_keys(&:to_sym)
        @options = Options::DEFAULTS.merge(redirect_uri: default_redirect_uri).merge(raw.compact).freeze
        check_options!(raw)
        @issuer_check = build_issuer_check
        @claim_map = build_claim_map
        @claims_request = build_claims_request
        @weakened_options = Weakening.list(@options, development: development?)
        freeze
      end

      # The claims parameter of the login request as a ClaimsRequest, or nil when the configuration leaves it out.
      attr_reader :weakened_options, :claims_request

      # The option as configured, or its default; a secret is still the lambda or the string the author gave.
      def option(name) = @options.fetch(name)

      # openid is always requested, whatever the configuration lists.
      def scopes = ["openid", *@options[:scopes].map(&:to_s)].uniq.freeze

      # What Login reads from the configuration; the issuer is the fixed one that the callback's iss must match.
      def login_options
        @options.slice(:nonce, :max_age, :userinfo, :keep_tokens)
                .merge(issuer: @options[:issuer], claims_request: @claims_request).freeze
      end

      # The client that reads the userinfo endpoint of a Loaded, or nil when the discovery announces none.
      def userinfo_http(loaded, client_factory: OAuth2::HttpClient::DEFAULT_CLIENT_FACTORY)
        url = loaded.document.userinfo_endpoint
        url && http_for(url, client_factory)
      end

      # Resolves the secrets, reads the discovery document and builds the objects that check each login. The document
      # is read once, here, so the endpoints are the ones the boot saw; client_factory is the HTTP client source.
      def load!(client_factory: OAuth2::HttpClient::DEFAULT_CLIENT_FACTORY)
        document = discovery_document(client_factory)
        token_auth = token_auth_for(document)
        algorithms = algorithms_for(document)
        client_secret = resolve(:client_secret)
        token_request = build_token_request(document, token_auth, client_factory, client_secret)
        revocation = build_revocation(document, token_auth, client_factory, client_secret)
        key_set = KeySet.new(http: http_for(document.jwks_uri, client_factory), jwks_uri: document.jwks_uri,
                             refresh_interval: @options[:jwks_refresh_interval])
        # A token without kid never refreshes the keys (single_key is HTTP free), so they are read here, at load.
        key_set.refresh!
        Loaded.new(authorization: build_authorization(document, token_request), token_request:, revocation:, key_set:,
                   id_token: build_id_token(key_set, algorithms, client_secret), claim_map: @claim_map,
                   issuer_check: @issuer_check, document:, token_auth:, algorithms:,
                   require_iss_param: require_iss_param_for(document))
      end

      def inspect = "#<#{self.class} #{@provider}>"

      private

      def fail!(message) = raise(ArgumentError, "provider #{@provider}: #{message}")

      def development? = Options::DEVELOPMENT_ENVS.include?(@env_name)

      def endpoint_overrides = @options.slice(*Options::ENDPOINT_OVERRIDES).compact

      def discovery_source = @options[:discovery] || @options[:issuer]

      def discovery_document(client_factory)
        http = http_for(discovery_source, client_factory)
        Discovery.new(issuer: @options[:issuer] || @options[:issuer_template], http:, discovery: @options[:discovery],
                      overrides: endpoint_overrides, ttl: @options[:discovery_ttl],
                      scheme_allowed: http.method(:allows_scheme?)).document
      end

      def build_token_request(document, token_auth, client_factory, client_secret)
        token_request_for(OAuth2::TokenRequest, document.token_endpoint, token_auth, client_factory, client_secret)
      end

      # nil when the discovery announces no revocation_endpoint: sign_out then only clears the session.
      def build_revocation(document, token_auth, client_factory, client_secret)
        url = document.revocation_endpoint
        url && token_request_for(Revocation, url, token_auth, client_factory, client_secret)
      end

      def token_request_for(klass, url, token_auth, client_factory, client_secret)
        klass.new(client_id: @options[:client_id], token_url: url, http: http_for(url, client_factory),
                  client_secret:, private_key: resolve(:private_key),
                  private_key_id: @options[:private_key_id], token_auth:, token_params: @options[:token_params])
      end

      def build_authorization(document, token_request)
        OAuth2::Authorization.new(
          provider: @provider, authorize_url: document.authorization_endpoint, client_id: @options[:client_id],
          redirect_uri: @options[:redirect_uri], token_request:, scopes:, pkce: @options[:pkce],
          params: @options[:params], response_mode: authorization_response_mode, state_ttl: @options[:state_ttl],
          session_key: @session_key, return_to_default: @return_to_default
        )
      end

      # :query is the provider's default, so only form_post goes into the request.
      def authorization_response_mode = @options[:response_mode] == :form_post ? :form_post : nil

      def build_id_token(key_set, algorithms, client_secret)
        IdToken.new(key_set:, issuer_check: @issuer_check, audience: @options[:client_id],
                    trusted_audiences: @options[:trusted_audiences], algorithms:, leeway: @options[:leeway],
                    check_azp: @options[:check_azp], max_age: @options[:max_age], claim_map: @claim_map,
                    client_secret:)
      end

      def http_for(url, client_factory)
        OAuth2::HttpClient.new(hosts: [URI(url).host], env_name: @env_name, timeout: @options[:timeout],
                               max_response_size: @options[:max_response_size], allow_http: @options[:allow_http],
                               client_factory:)
      end

      # A secret given as a lambda is read here, so it is never held as a plain value after load!.
      def resolve(name)
        value = @options[name]
        value.respond_to?(:call) ? value.call : value
      end
    end
  end
end
