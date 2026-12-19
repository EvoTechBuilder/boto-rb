# frozen_string_literal: true

module Boto
  module Oidc
    class ProviderConfig
      # Picks the values the provider announces in its discovery when the configuration leaves them out. An explicit
      # option always wins; without an announced list, the static fallback applies.
      module Announced
        private

        def token_auth_for(document)
          return @options[:token_auth] if @options[:token_auth]
          return static_token_auth unless document.token_auth_methods

          announced_token_auth(document.token_auth_methods)
        end

        # The first method this configuration can use, in the order the boot prefers.
        def announced_token_auth(announced)
          chosen = token_auth_order.find { |method| announced.include?(method.to_s) }
          return chosen if chosen

          raise DiscoveryError,
                "provider #{@provider}: discovery announces no token_endpoint_auth_method this configuration can use"
        end

        def token_auth_order
          order = []
          order << :private_key_jwt if @options[:private_key]
          order.push(:client_secret_basic, :client_secret_post) if @options[:client_secret]
          order << :none
          # Last on purpose: a provider that announces none or a client_secret method keeps the choice it always got.
          order << :client_secret_jwt if @options[:client_secret]
          order
        end

        def static_token_auth
          return :private_key_jwt if @options[:private_key]
          return :client_secret_basic if @options[:client_secret]

          :none
        end

        # Only the asymmetric algorithms the provider signs with; none and HS* never reach the id_token check.
        def algorithms_for(document)
          return @options[:algorithms] if @options[:algorithms]

          supported = Array(document.id_token_algorithms).grep(IdToken::ASYMMETRIC_ALGORITHM)
          supported.empty? ? IdToken::DEFAULT_ALGORITHMS : supported
        end

        def require_iss_param_for(document)
          explicit = @options[:require_iss_param]
          explicit.nil? ? document.iss_parameter == true : explicit
        end
      end
    end
  end
end
