# frozen_string_literal: true

require "uri"

module Boto
  module Oidc
    # Reads the provider's openid-configuration and checks it against the issuer the app expects.
    # The app's endpoint overrides win over what the provider announces.
    class Discovery
      WELL_KNOWN_PATH = "/.well-known/openid-configuration"
      ENDPOINTS = %i[authorization_endpoint token_endpoint userinfo_endpoint jwks_uri
                     end_session_endpoint revocation_endpoint].freeze
      REQUIRED_ENDPOINTS = %i[authorization_endpoint token_endpoint jwks_uri].freeze
      MIN_TTL = 300
      MAX_TTL = 86_400
      DEFAULT_TTL = MIN_TTL
      HTTP_OK = 200
      HTTPS_SCHEME = "https"
      HTTPS_ONLY = ->(uri) { uri.scheme.to_s.downcase == HTTPS_SCHEME }
      CACHE_CONTROL = "cache-control"
      MAX_AGE = /\bmax-age=(\d+)/
      JSON_HEADERS = { "accept" => "application/json" }.freeze

      # What the provider announces beside its endpoints; nil when it does not, or when discovery is off.
      ANNOUNCED = %i[token_auth_methods id_token_algorithms iss_parameter].freeze
      TOKEN_AUTH_METHODS_KEY = "token_endpoint_auth_methods_supported"
      ID_TOKEN_ALGORITHMS_KEY = "id_token_signing_alg_values_supported"
      ISS_PARAMETER_KEY = "authorization_response_iss_parameter_supported"

      Document = Data.define(:issuer, *ENDPOINTS, *ANNOUNCED)

      # discovery: nil uses <issuer>/.well-known/openid-configuration, a String is the URL, false turns it off.
      # ttl: nil takes the Cache-Control max-age, within MIN_TTL and MAX_TTL; an Integer is used as is.
      # scheme_allowed is the HTTP client's own rule (HttpClient#allows_scheme?), so a scheme is judged the same way.
      def initialize(issuer:, http:, discovery: nil, overrides: {}, ttl: nil, scheme_allowed: HTTPS_ONLY, clock: Time)
        @issuer = issuer
        @http = http
        @scheme_allowed = scheme_allowed
        @clock = clock
        @ttl = ttl
        @overrides = overrides.compact.freeze
        @url = discovery_url(discovery)
        check_overrides!
        return unless @url.nil?

        check_required_overrides!
        @document = build({})
      end

      def document
        return @document if @url.nil? || fresh?

        fetch
      end

      private

      def discovery_url(discovery)
        return if discovery == false
        return discovery if discovery

        # Auth0 issuers end in "/", so the well-known path must not get a second one.
        "#{@issuer.delete_suffix('/')}#{WELL_KNOWN_PATH}"
      end

      def check_overrides!
        unknown = @overrides.keys - ENDPOINTS
        raise ArgumentError, "unknown endpoint override: #{unknown.join(', ')}" if unknown.any?

        insecure = @overrides.keys.reject { |name| secure?(@overrides[name]) }
        raise ArgumentError, "endpoints must use https: #{insecure.join(', ')}" if insecure.any?
      end

      def check_required_overrides!
        missing = REQUIRED_ENDPOINTS - @overrides.keys
        raise ArgumentError, "discovery: false needs #{missing.join(', ')}" if missing.any?
      end

      def fresh?
        @document && @clock.now < @expires_at
      end

      def fetch
        response = @http.get(@url, headers: JSON_HEADERS)
        @document = build(metadata_from(response))
        @expires_at = @clock.now + ttl_for(response.headers)
        @document
      end

      def metadata_from(response)
        raise DiscoveryError, "discovery answered #{response.status}" unless response.status == HTTP_OK
        raise DiscoveryError, "discovery is not a JSON object" unless response.body.is_a?(Hash)
        raise DiscoveryError, "issuer does not match the configured issuer" unless response.body["issuer"] == @issuer

        response.body
      end

      def build(metadata)
        endpoints = ENDPOINTS.to_h { |name| [name, @overrides.fetch(name) { metadata[name.to_s] }] }
        missing = REQUIRED_ENDPOINTS.select { |name| endpoints[name].nil? }
        raise DiscoveryError, "discovery does not announce #{missing.join(', ')}" if missing.any?

        insecure = endpoints.keys.reject { |name| endpoints[name].nil? || secure?(endpoints[name]) }
        raise DiscoveryError, "discovery endpoints must use https: #{insecure.join(', ')}" if insecure.any?

        Document.new(issuer: @issuer, **endpoints, **announced(metadata))
      end

      def announced(metadata)
        {
          token_auth_methods: string_list(metadata[TOKEN_AUTH_METHODS_KEY]),
          id_token_algorithms: string_list(metadata[ID_TOKEN_ALGORITHMS_KEY]),
          iss_parameter: boolean_or_nil(metadata[ISS_PARAMETER_KEY])
        }
      end

      def string_list(value)
        return unless value.is_a?(Array) && value.all?(String)

        value.map(&:freeze).freeze
      end

      def boolean_or_nil(value) = [true, false].include?(value) ? value : nil

      def secure?(url)
        return false unless url.is_a?(String)

        @scheme_allowed.call(URI.parse(url))
      rescue URI::InvalidURIError
        false
      end

      def ttl_for(headers)
        return @ttl if @ttl

        (cache_max_age(headers) || DEFAULT_TTL).clamp(MIN_TTL, MAX_TTL)
      end

      def cache_max_age(headers)
        control = headers.find { |name, _| name.to_s.casecmp?(CACHE_CONTROL) }&.last
        control.to_s[MAX_AGE, 1]&.to_i
      end
    end
  end
end
