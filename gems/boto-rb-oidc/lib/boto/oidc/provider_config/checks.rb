# frozen_string_literal: true

module Boto
  module Oidc
    class ProviderConfig
      # The boot checks of a provider's options. Each raises ArgumentError through fail!, names the option and never
      # the value, so a secret that was mistyped does not end up in the boot log.
      module Checks
        TOKEN_AUTH_SECRET = %i[client_secret_basic client_secret_post].freeze
        PROTOCOL_TOKEN_PARAMS = OAuth2::TokenRequest::PROTOCOL_PARAMS

        private

        def check_options!(raw)
          check_names!(raw)
          Options::REQUIRED.each { |name| fail!("#{name} is required") if @options[name].nil? }
          @options.each { |name, value| check_value!(name, value) }
          check_discovery!
          check_urls!
          check_reserved!
          check_token_secret!
          check_algorithms!
        end

        def check_value!(name, value)
          fail!("#{name} has an invalid value") unless Options::RULES.fetch(name).call(value)
        end

        def check_names!(raw)
          Options::REFUSED_OPTIONS.each { |name, reason| fail!("#{name} is refused: #{reason}") if raw.key?(name) }
          unknown = raw.keys - Options::DEFAULTS.keys
          fail!("unknown option #{unknown.join(', ')}") unless unknown.empty?
        end

        # The template has no tenant of its own, so its discovery must come from a URL that names the tenant.
        def check_discovery!
          discovery = @options[:discovery]
          fail!("issuer_template needs a discovery URL") if @options[:issuer_template] && !discovery.is_a?(String)
          return unless discovery == false

          missing = Discovery::REQUIRED_ENDPOINTS - endpoint_overrides.keys
          fail!("discovery: false needs #{missing.join(', ')}") unless missing.empty?
        end

        def check_urls!
          Options::URL_OPTIONS.each { |name| check_url!(name, @options[name]) }
          check_url!(:discovery, discovery_source) unless @options[:discovery] == false
        end

        # The rule is the HTTP client's own, so a URL refused here is one the client would refuse at the first request.
        def check_url!(name, value)
          return if value.nil?

          uri = parsed_url(value)
          fail!("#{name} must be an absolute URL") unless uri&.host
          fail!("#{name} must use https") unless url_client.allows_scheme?(uri)
        end

        def parsed_url(value)
          URI.parse(value) if value.is_a?(String)
        rescue URI::InvalidURIError
          nil
        end

        def check_reserved!
          check_reserved_names!(:params, @options[:params].keys, Options::REFUSED_PARAMS)
          check_reserved_names!(:token_params, @options[:token_params].keys, PROTOCOL_TOKEN_PARAMS)
        end

        def check_reserved_names!(option, names, reserved)
          overlap = names.map(&:to_s) & reserved
          fail!("#{option} cannot set #{overlap.join(', ')}") unless overlap.empty?
        end

        def check_token_secret!
          auth = @options[:token_auth]
          fail!("#{auth} needs client_secret") if TOKEN_AUTH_SECRET.include?(auth) && @options[:client_secret].nil?
          fail!("private_key_jwt needs private_key") if auth == :private_key_jwt && @options[:private_key].nil?
        end

        # Only the asymmetric algorithms pass: none and HS* would let a public key stand in for an HMAC secret.
        def check_algorithms!
          refused = Array(@options[:algorithms]).grep_v(IdToken::ASYMMETRIC_ALGORITHM)
          fail!("algorithms refuses #{refused.size} value(s): only RS, PS, ES and EdDSA are accepted") if refused.any?
        end

        def build_issuer_check
          IssuerCheck.new(issuer: @options[:issuer], issuer_template: @options[:issuer_template],
                          tenants: @options[:tenants])
        rescue ArgumentError => e
          fail!(e.message)
        end

        def build_claim_map
          ClaimMap.new(claims: @options[:claims], require_claims: @options[:require_claims])
        rescue ArgumentError => e
          fail!(e.message)
        end

        def url_client
          OAuth2::HttpClient.new(hosts: [], env_name: @env_name, allow_http: @options[:allow_http])
        end
      end
    end
  end
end
