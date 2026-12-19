# frozen_string_literal: true

module Boto
  module Oidc
    class ProviderConfig
      # The options of an OIDC provider, with their defaults and the rule each value must follow. A nil in the
      # configuration means "the default", so every default here is what the provider gets when the option is left out.
      module Options
        DEVELOPMENT_ENVS = OAuth2::HttpClient::DEVELOPMENT_ENVS
        ENDPOINT_OVERRIDES = Discovery::ENDPOINTS
        URL_OPTIONS = (ENDPOINT_OVERRIDES + %i[redirect_uri post_logout_redirect_uri]).freeze
        REQUIRED = %i[client_id redirect_uri].freeze
        DEFAULT_SCOPES = %w[openid email profile].freeze
        DEFAULT_STATE_TTL = 600
        # Set by the gem itself in the authorization request, so params cannot override them; code is the callback's.
        REFUSED_PARAMS = (OAuth2::Authorization::PROTOCOL_PARAMS + %w[code]).freeze
        # Refused with their own reason, because the option name alone would not tell the author why.
        REFUSED_OPTIONS = { response_type: "only the code flow exists; implicit and hybrid are refused" }.freeze

        DEFAULTS = {
          issuer: nil, issuer_template: nil, tenants: nil, discovery: nil, discovery_ttl: nil,
          authorization_endpoint: nil, token_endpoint: nil, userinfo_endpoint: nil, jwks_uri: nil,
          end_session_endpoint: nil, revocation_endpoint: nil,
          client_id: nil, client_secret: nil, private_key: nil, private_key_id: nil, token_auth: nil,
          scopes: DEFAULT_SCOPES, response_mode: :query, redirect_uri: nil, post_logout_redirect_uri: nil,
          pkce: :s256, nonce: true, state_ttl: DEFAULT_STATE_TTL, params: {}, token_params: {},
          algorithms: nil, leeway: IdToken::DEFAULT_LEEWAY, max_age: nil, check_azp: true,
          require_iss_param: nil, require_claims: {}, claims: {}, claims_request: nil,
          trusted_audiences: [].freeze, userinfo: false, keep_tokens: false,
          jwks_refresh_interval: KeySet::DEFAULT_REFRESH_INTERVAL, timeout: OAuth2::HttpClient::DEFAULT_TIMEOUT,
          max_response_size: OAuth2::HttpClient::DEFAULT_MAX_RESPONSE_SIZE, allow_http: nil
        }.freeze

        OPTIONAL_STRING = ->(value) { value.nil? || OAuth2::OptionRules::STRING.call(value) }
        BOOLEAN = ->(value) { [true, false].include?(value) }
        NON_NEGATIVE_INTEGER = ->(value) { value.is_a?(Integer) && value >= 0 }
        OPTIONAL_NON_NEGATIVE_INTEGER = ->(value) { value.nil? || NON_NEGATIVE_INTEGER.call(value) }
        OPTIONAL_POSITIVE_INTEGER = ->(value) { value.nil? || OAuth2::OptionRules::POSITIVE_INTEGER.call(value) }
        OPTIONAL_BOOLEAN = ->(value) { value.nil? || BOOLEAN.call(value) }
        ALGORITHM_LIST = ->(value) { value.nil? || (value.is_a?(Array) && !value.empty? && value.all?(String)) }
        SCOPE_LIST = ->(value) { value.is_a?(Array) && value.all?(&OAuth2::OptionRules::SCOPE_NAME) }
        DISCOVERY = ->(value) { value.nil? || value == false || OPTIONAL_STRING.call(value) }
        TOKEN_AUTH = ->(value) { value.nil? || OAuth2::TokenRequest::TOKEN_AUTHS.include?(value) }
        TENANTS = ->(value) { value.nil? || value == :any || value.is_a?(Array) }
        STRING_LIST = ->(value) { value.is_a?(Array) && value.all?(String) }
        OPTIONAL_HASH = ->(value) { value.nil? || value.is_a?(Hash) }

        RULES = {
          issuer: OPTIONAL_STRING, issuer_template: OPTIONAL_STRING, tenants: TENANTS, discovery: DISCOVERY,
          discovery_ttl: OPTIONAL_POSITIVE_INTEGER,
          **ENDPOINT_OVERRIDES.to_h { |name| [name, OPTIONAL_STRING] },
          client_id: OAuth2::OptionRules::STRING, client_secret: OAuth2::OptionRules::SECRET,
          private_key: OAuth2::OptionRules::PRIVATE_KEY, private_key_id: OPTIONAL_STRING,
          token_auth: TOKEN_AUTH,
          scopes: SCOPE_LIST, response_mode: OAuth2::OptionRules.one_of(%i[query form_post]),
          redirect_uri: OAuth2::OptionRules::STRING, post_logout_redirect_uri: OPTIONAL_STRING,
          pkce: OAuth2::OptionRules.one_of([:s256, :plain, false]), nonce: BOOLEAN,
          state_ttl: OAuth2::OptionRules::POSITIVE_INTEGER, params: OAuth2::OptionRules::HASH,
          token_params: OAuth2::OptionRules::HASH, algorithms: ALGORITHM_LIST,
          leeway: NON_NEGATIVE_INTEGER, max_age: OPTIONAL_NON_NEGATIVE_INTEGER, check_azp: BOOLEAN,
          require_iss_param: OPTIONAL_BOOLEAN, require_claims: OAuth2::OptionRules::HASH,
          claims: OAuth2::OptionRules::HASH, claims_request: OPTIONAL_HASH, trusted_audiences: STRING_LIST,
          userinfo: BOOLEAN, keep_tokens: BOOLEAN,
          jwks_refresh_interval: OAuth2::OptionRules::POSITIVE_NUMBER, timeout: OAuth2::OptionRules::POSITIVE_NUMBER,
          max_response_size: OAuth2::OptionRules::POSITIVE_INTEGER, allow_http: OPTIONAL_BOOLEAN
        }.freeze
      end
    end
  end
end
