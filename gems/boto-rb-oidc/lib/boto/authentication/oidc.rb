# frozen_string_literal: true

require "jwt"
require "uri"

module Boto
  class Authentication
    # Bearer access token of an OpenID Connect provider. The key is the provider's, found by kid in the JWKS
    # that #load! read at start; the audience must be this API. A request makes no HTTP, except the JWKS refresh
    # that KeySet allows for an unknown kid (at most one per refresh interval).
    class Oidc < Jwt
      DEFAULT_ALGORITHMS = Boto::Oidc::IdToken::DEFAULT_ALGORITHMS
      ASYMMETRIC_ALGORITHM = Boto::Oidc::IdToken::ASYMMETRIC_ALGORITHM
      DEFAULT_LEEWAY = Boto::Oidc::IdToken::DEFAULT_LEEWAY
      DEFAULT_TIMEOUT = Boto::OAuth2::HttpClient::DEFAULT_TIMEOUT
      DEFAULT_REFRESH_INTERVAL = Boto::Oidc::KeySet::DEFAULT_REFRESH_INTERVAL
      WELL_KNOWN_PATH = Boto::Oidc::Discovery::WELL_KNOWN_PATH
      OPENID_SCHEME = "openIdConnect"
      HTTPS_SCHEME = "https"
      HTTP_SCHEME = "http"
      POLICY_OPTIONS = %i[audience algorithms leeway require_claims scopes realm].freeze
      KEY_OPTIONS = %i[issuer issuer_template tenants discovery jwks_uri http allow_http timeout
                       jwks_refresh_interval login_path].freeze
      SOURCE_ERROR = "the :oidc strategy needs issuer: (bearer tokens), login_path: (a browser's session) or both"
      ISSUE_ERROR = "the :oidc strategy only verifies tokens; the identity provider issues them"
      AUDIENCE_ERROR = "audience: is required: a String or a list of Strings, the identifier of this API"
      ALGORITHMS_ERROR = "algorithms must be a non-empty list of asymmetric algorithms (RS, PS, ES or EdDSA); " \
                         "none and HS* are refused"
      SCOPES_ERROR = "scopes must be a list of Strings"
      DISCOVERY_OFF_ERROR = "discovery: false needs jwks_uri:"
      TEMPLATE_ERROR = "issuer_template needs jwks_uri: and a discovery: URL (the OpenAPI links it)"

      # Skips the load! that Authentication runs on build: the JWKS is HTTP, and boto openapi builds the app offline.
      # The base initialize is only configure plus that load!, so not calling super is the point.
      def initialize(**) # rubocop:disable Lint/MissingSuper
        configure(**)
      end

      # The session of a browser wins; a bearer token is checked only when the strategy has an issuer.
      def call(env)
        @session_reader&.principal(env) || (bearer_principal(env) if @bearer)
      end

      def attach(app)
        @session_reader = @login_path && SessionReader.attached(app, @login_path)
      end

      def unauthorized(env) = @session_reader ? @session_reader.response(env, login_challenge) : super

      # The provider issues the tokens; a resource server has no key to sign with.
      def issue(*, **) = raise(ArgumentError, ISSUE_ERROR)

      private

      def configure(**options)
        check_unknown!(options)
        @allow_http = options[:allow_http]
        @login_path = options[:login_path] && SessionReader.check_path!(options[:login_path])
        @bearer = %i[issuer issuer_template].any? { options.key?(it) }
        raise ArgumentError, SOURCE_ERROR unless @bearer || @login_path
        return unless @bearer

        configure_policy(options)
        configure_keys(options)
        @decode_options = build_decode_options
        @key_finder = method(:signing_key).to_proc
      end

      # Sent with the 401 only when bearer tokens are accepted too: a session-only login has no Bearer to offer.
      def login_challenge = (challenge if @bearer)

      def bearer_principal(env)
        claims = verified_claims(env)
        authenticate(claims) if claims
      end

      def configure_policy(options)
        @audience = validate_audience(options.fetch(:audience) { raise ArgumentError, AUDIENCE_ERROR })
        @algorithms = validate_asymmetric(options.fetch(:algorithms, DEFAULT_ALGORITHMS))
        @leeway = validate_leeway(options.fetch(:leeway, DEFAULT_LEEWAY))
        @require_claims = validate_require_claims(options.fetch(:require_claims, {}))
        @scopes = validate_scopes(options.fetch(:scopes, []))
        @challenge = %(Bearer realm="#{validate_string(options.fetch(:realm, DEFAULT_REALM), :realm)}").freeze
      end

      def configure_keys(options)
        @issuer_check = Boto::Oidc::IssuerCheck.new(issuer: options[:issuer],
                                                    issuer_template: options[:issuer_template],
                                                    tenants: options[:tenants])
        @issuer = options[:issuer]
        @discovery = options[:discovery]
        @jwks_uri = secure_url!(:jwks_uri, options[:jwks_uri])
        @openid_configuration_url = secure_url!(:discovery, openid_url(options))
        check_sources!(options)
        @refresh_interval = validate_seconds(options.fetch(:jwks_refresh_interval, DEFAULT_REFRESH_INTERVAL),
                                             :jwks_refresh_interval)
        @timeout = validate_seconds(options.fetch(:timeout, DEFAULT_TIMEOUT), :timeout)
        @http = options.fetch(:http) { default_http }
        @key_set = nil
        @security_scheme = { "type" => OPENID_SCHEME, "openIdConnectUrl" => @openid_configuration_url }.freeze
      end

      def load_secrets
        return unless @bearer

        jwks_uri = @jwks_uri || discovered_jwks_uri
        @key_set = Boto::Oidc::KeySet.new(http: @http, jwks_uri: jwks_uri, refresh_interval: @refresh_interval)
        @key_set.refresh!
      end

      def discovered_jwks_uri
        discovery = Boto::Oidc::Discovery.new(issuer: @issuer, http: @http, discovery: @discovery,
                                              scheme_allowed: @http.method(:allows_scheme?))
        discovery.document.jwks_uri
      end

      # Runs on every request. The allowed algorithms are checked before the key is looked up, so an HS256 or none
      # token never reaches the JWKS. A failed signature, claim or key lookup answers nil (401), never an error.
      def verified_claims(env)
        token = bearer_token(env)
        return unless token

        payload, _header = JWT.decode(token, nil, true, @decode_options, &@key_finder)
        payload if accepted?(payload)
      rescue JWT::DecodeError
        nil
      end

      # Without kid the token may only use the single signing key of the JWKS for its algorithm (Core 10.1).
      def signing_key(header)
        kid = header["kid"]
        return @key_set&.key(kid) if kid.is_a?(String)

        @key_set&.single_key(header["alg"])
      end

      def accepted?(payload)
        @issuer_check.match?(payload["iss"], payload) && required_claims?(payload) && scopes?(payload)
      end

      def required_claims?(payload)
        @require_claims.all? { |name, expected| claim_matches?(payload[name], expected) }
      end

      def claim_matches?(actual, expected)
        expected.is_a?(Array) ? expected.include?(actual) : actual == expected
      end

      def scopes?(payload)
        return true if @scopes.empty?

        granted = [*scope_list(payload["scope"]), *scope_list(payload["scp"])]
        @scopes.all? { granted.include?(it) }
      end

      def scope_list(value)
        case value
        when String then value.split
        when Array then value
        else []
        end
      end

      def build_decode_options
        {
          algorithms: @algorithms, leeway: @leeway, aud: @audience, verify_aud: true,
          verify_iat: { leeway: @leeway }, required_claims: REQUIRED_CLAIMS
        }.freeze
      end

      def check_unknown!(options)
        unknown = options.keys - POLICY_OPTIONS - KEY_OPTIONS
        raise ArgumentError, "unknown :oidc option(s): #{unknown.join(', ')}" if unknown.any?
      end

      def check_sources!(options)
        raise ArgumentError, DISCOVERY_OFF_ERROR if options[:discovery] == false && @jwks_uri.nil?
        return unless options[:issuer_template]
        raise ArgumentError, TEMPLATE_ERROR unless @jwks_uri && options[:discovery].is_a?(String)
      end

      # The URL the OpenAPI links: the discovery URL the app gave, or the issuer's well-known one.
      def openid_url(options)
        discovery = options[:discovery]
        return discovery if discovery.is_a?(String)
        return unless options[:issuer]

        "#{options[:issuer].delete_suffix('/')}#{WELL_KNOWN_PATH}"
      end

      def default_http
        urls = [@openid_configuration_url, @jwks_uri].compact
        Boto::OAuth2::HttpClient.new(hosts: urls.map { URI(it).host }.uniq, timeout: @timeout, allow_http: @allow_http)
      end

      def secure_url!(name, url)
        return if url.nil?
        raise ArgumentError, "#{name} must be a URL String" unless url.is_a?(String)
        raise ArgumentError, "#{name} must use https" unless secure_scheme?(URI.parse(url).scheme)

        url.dup.freeze
      rescue URI::InvalidURIError
        raise ArgumentError, "#{name} is not a valid URL"
      end

      def secure_scheme?(scheme) = scheme == HTTPS_SCHEME || (scheme == HTTP_SCHEME && @allow_http == true)

      def validate_audience(audience)
        names = audience.is_a?(Array) ? audience : [audience]
        raise ArgumentError, AUDIENCE_ERROR unless !names.empty? && names.all? { non_empty_string?(it) }

        Boto::Security::Secrets.frozen_copy(audience)
      end

      def validate_asymmetric(algorithms)
        unless algorithms.is_a?(Array) && !algorithms.empty? &&
               algorithms.all? { it.is_a?(String) && ASYMMETRIC_ALGORITHM.match?(it) }
          raise ArgumentError, ALGORITHMS_ERROR
        end

        Boto::Security::Secrets.frozen_copy(algorithms)
      end

      def validate_require_claims(claims)
        raise ArgumentError, "require_claims must be a Hash of claim => value or list" unless claims.is_a?(Hash)

        claims.to_h { |name, expected| [name.to_s.freeze, freeze_expected(expected)] }.freeze
      end

      def freeze_expected(expected) = expected.is_a?(Array) ? expected.map(&:freeze).freeze : expected.freeze

      def validate_scopes(scopes)
        raise ArgumentError, SCOPES_ERROR unless scopes.is_a?(Array) && scopes.all? { non_empty_string?(it) }

        scopes.map(&:freeze).freeze
      end

      def validate_seconds(value, name)
        raise ArgumentError, "#{name} must be a number >= 0" unless value.is_a?(Numeric) && value >= 0

        value
      end

      def validate_string(value, name)
        raise ArgumentError, "#{name} must be a non-empty String" unless non_empty_string?(value)

        value
      end

      def non_empty_string?(value) = value.is_a?(String) && !value.empty?
    end
  end
end
