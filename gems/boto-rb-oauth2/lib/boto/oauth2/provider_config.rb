# frozen_string_literal: true

require "openssl"
require "uri"

module Boto
  module OAuth2
    # The options of one OAuth 2.0 provider, checked at boot and frozen. A secret given as a lambda stays a lambda
    # until load!, which resolves it and builds the objects that hold it.
    class ProviderConfig
      Loaded = Data.define(:authorization, :token_request, :profile)

      COMMON_DEFAULTS = {
        scopes: [], pkce: :s256, params: {}, response_mode: :query, token_auth: TokenRequest::DEFAULT_TOKEN_AUTH,
        token_params: {}, state_ttl: 600, timeout: HttpClient::DEFAULT_TIMEOUT,
        max_response_size: HttpClient::DEFAULT_MAX_RESPONSE_SIZE, allow_http: nil
      }.freeze
      OAUTH2_DEFAULTS = {
        revocation_url: nil, scope_separator: " ", token_response: :json,
        token_headers: TokenRequest::DEFAULT_TOKEN_HEADERS
      }.freeze
      COMMON_OPTIONS = (COMMON_DEFAULTS.keys + %i[client_id client_secret private_key private_key_id redirect_uri])
                       .freeze
      OAUTH2_OPTIONS = (OAUTH2_DEFAULTS.keys + %i[authorize_url token_url profile]).freeze
      REQUIRED = %i[client_id redirect_uri authorize_url token_url profile].freeze
      URL_OPTIONS = %i[authorize_url token_url revocation_url redirect_uri].freeze
      PKCE_KINDS = [:s256, :plain, false].freeze
      RESPONSE_MODES = [nil, :query, :form_post].freeze
      FORM_POST = :form_post
      TOKEN_AUTH_SECRET = %i[client_secret_basic client_secret_post client_secret_jwt].freeze
      VALUE_RULES = {
        client_id: OptionRules::STRING, client_secret: OptionRules::SECRET,
        private_key: OptionRules::PRIVATE_KEY,
        private_key_id: ->(value) { value.nil? || value.is_a?(String) },
        scopes: ->(value) { value.is_a?(Array) && value.all?(&OptionRules::SCOPE_NAME) },
        scope_separator: ->(value) { value.is_a?(String) }, pkce: ->(value) { PKCE_KINDS.include?(value) },
        params: OptionRules::HASH, token_params: OptionRules::HASH, token_headers: OptionRules::HASH,
        response_mode: ->(value) { RESPONSE_MODES.include?(value) },
        token_auth: ->(value) { TokenRequest::TOKEN_AUTHS.include?(value) },
        token_response: ->(value) { TokenRequest::TOKEN_RESPONSES.include?(value) },
        state_ttl: OptionRules::POSITIVE_INTEGER, max_response_size: OptionRules::POSITIVE_INTEGER,
        timeout: OptionRules::POSITIVE_NUMBER,
        allow_http: ->(value) { [nil, true, false].include?(value) },
        profile: ->(value) { value.is_a?(Class) && value < Profile }
      }.freeze

      def initialize(provider:, options:, default_redirect_uri: nil, env_name: nil,
                     session_key: Authorization::DEFAULT_SESSION_KEY,
                     return_to_default: Authorization::DEFAULT_RETURN_TO)
        @provider = provider.to_s.freeze
        @env_name = env_name&.to_s
        @session_key = session_key.to_s.freeze
        @return_to_default = return_to_default
        @options = merged(options.to_h.transform_keys(&:to_sym), default_redirect_uri).freeze
        check_options!
        freeze
      end

      def revocation_url = @options[:revocation_url]

      # Resolves the secrets and builds the token request, the authorization and the profile.
      def load!(client_factory: HttpClient::DEFAULT_CLIENT_FACTORY)
        token_request = build_token_request(client_factory)
        Loaded.new(authorization: build_authorization(token_request), token_request:,
                   profile: build_profile(client_factory))
      end

      # An OAuth 2.0 provider has no OIDC login options, no userinfo and no weakening rule of its own.
      def login_options = {}

      def userinfo_http(_loaded, **) = nil

      def weakened_options = []

      private

      def fail!(message) = raise(ArgumentError, "provider #{@provider}: #{message}")

      def merged(raw, default_redirect_uri)
        oauth2 = raw.fetch(:oauth2, nil)
        fail!("oauth2 must be a Hash") unless oauth2.is_a?(Hash)

        oauth2 = oauth2.transform_keys(&:to_sym)
        check_unknown!(raw.keys - [:oauth2], COMMON_OPTIONS, "")
        check_unknown!(oauth2.keys, OAUTH2_OPTIONS, "oauth2 ")
        COMMON_DEFAULTS.merge(OAUTH2_DEFAULTS, { redirect_uri: default_redirect_uri })
                       .merge(raw.except(:oauth2), oauth2)
      end

      def check_unknown!(keys, allowed, scope)
        unknown = keys - allowed
        fail!("unknown #{scope}option #{unknown.join(', ')}") unless unknown.empty?
      end

      def check_options!
        REQUIRED.each { |name| fail!("#{name} is required") if @options[name].nil? }
        @options.each { |name, value| check_value!(name, value) unless URL_OPTIONS.include?(name) }
        URL_OPTIONS.each { |name| check_url!(name, @options[name]) }
        check_profile!
        check_reserved!
        check_token_secret!
      end

      def check_value!(name, value)
        fail!("#{name} has an invalid value") unless VALUE_RULES.fetch(name).call(value)
      end

      # The rule is the HTTP client's own, so a URL refused here is one the client would refuse at the first request.
      def check_url!(name, value)
        return if value.nil?

        uri = parsed_url(value)
        fail!("#{name} has an invalid value") unless uri&.host
        fail!("#{name} must use https") unless http_client([]).allows_scheme?(uri)
      end

      def parsed_url(value)
        URI.parse(value) if value.is_a?(String)
      rescue URI::InvalidURIError
        nil
      end

      def check_profile!
        profile = @options.fetch(:profile)
        fail!("profile must declare issuer") unless OptionRules::STRING.call(profile.issuer)
        fail!("profile must declare hosts") if profile.hosts.empty?
      end

      def check_reserved!
        check_names!(:params, @options[:params].keys, Authorization::PROTOCOL_PARAMS)
        check_names!(:token_params, @options[:token_params].keys, TokenRequest::PROTOCOL_PARAMS)
        check_names!(:token_headers, @options[:token_headers].keys.map { it.to_s.downcase }, TokenRequest::RESERVED_HEADERS)
      end

      def check_names!(option, names, reserved)
        overlap = names.map(&:to_s) & reserved
        fail!("#{option} cannot set #{overlap.join(', ')}") unless overlap.empty?
      end

      def check_token_secret!
        auth = @options[:token_auth]
        fail!("#{auth} needs client_secret") if TOKEN_AUTH_SECRET.include?(auth) && @options[:client_secret].nil?
        fail!("private_key_jwt needs private_key") if auth == :private_key_jwt && @options[:private_key].nil?
      end

      def http_client(hosts, client_factory: HttpClient::DEFAULT_CLIENT_FACTORY)
        HttpClient.new(hosts:, env_name: @env_name, timeout: @options[:timeout],
                       max_response_size: @options[:max_response_size], allow_http: @options[:allow_http],
                       client_factory:)
      end

      def build_token_request(client_factory)
        token_url = @options.fetch(:token_url)
        TokenRequest.new(
          client_id: @options.fetch(:client_id), token_url:,
          http: http_client([URI(token_url).host], client_factory:),
          client_secret: resolve(:client_secret), private_key: resolve(:private_key),
          private_key_id: @options[:private_key_id], token_auth: @options[:token_auth],
          token_params: @options[:token_params], token_headers: @options[:token_headers],
          token_response: @options[:token_response]
        )
      end

      def build_authorization(token_request)
        Authorization.new(
          provider: @provider, authorize_url: @options.fetch(:authorize_url), client_id: @options.fetch(:client_id),
          redirect_uri: @options.fetch(:redirect_uri), token_request:, scopes: @options[:scopes],
          scope_separator: @options[:scope_separator], pkce: @options[:pkce], params: @options[:params],
          response_mode: authorization_response_mode, state_ttl: @options[:state_ttl], session_key: @session_key,
          return_to_default: @return_to_default
        )
      end

      # :query is the provider's default, so it is left out of the request.
      def authorization_response_mode = @options[:response_mode] == FORM_POST ? FORM_POST : nil

      def build_profile(client_factory)
        profile = @options.fetch(:profile)
        profile.new(http: http_client(profile.hosts, client_factory:))
      end

      # A secret given as a lambda is read here, so it is never held as a plain value in the configuration.
      def resolve(name)
        value = @options[name]
        value.respond_to?(:call) ? value.call : value
      end
    end
  end
end
