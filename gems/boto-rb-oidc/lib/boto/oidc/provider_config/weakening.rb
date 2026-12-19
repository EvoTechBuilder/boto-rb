# frozen_string_literal: true

module Boto
  module Oidc
    class ProviderConfig
      # The choices that work but weaken the login. They are accepted: the boot warns about each one and the
      # boto check lists it, so a weaker setting is never silent.
      module Weakening
        Entry = Data.define(:option, :reason)
        MAX_LEEWAY = 300
        MAX_STATE_TTL = 3_600

        # Each rule takes the resolved options and whether the environment is development or test.
        RULES = [
          [:pkce, ->(options, _development) { [false, :plain].include?(options[:pkce]) },
           "without S256 PKCE, an intercepted code can be redeemed"],
          [:nonce, ->(options, _development) { options[:nonce] == false },
           "an id_token from another login is accepted"],
          [:check_azp, ->(options, _development) { options[:check_azp] == false },
           "an id_token with more than one audience is not checked for azp"],
          [:require_iss_param, ->(options, _development) { options[:require_iss_param] == false },
           "the iss of the callback is not required (RFC 9207)"],
          [:allow_http, ->(options, development) { options[:allow_http] && !development },
           "endpoints may use plain http outside development"],
          [:response_mode, ->(options, _development) { options[:response_mode] == :form_post },
           "the callback is a POST, so the state is the only check on it"],
          [:keep_tokens, ->(options, _development) { options[:keep_tokens] },
           "the provider's tokens stay in the session"],
          [:leeway, ->(options, _development) { options[:leeway] > MAX_LEEWAY },
           "the clock tolerance is above 5 minutes"],
          [:state_ttl, ->(options, _development) { options[:state_ttl] > MAX_STATE_TTL },
           "the login state stays valid for more than an hour"],
          [:tenants, ->(options, _development) { options[:issuer_template] && options[:tenants].nil? },
           "every tenant of the issuer template is accepted"],
          [:algorithms,
           ->(options, _development) { Array(options[:algorithms]).any? { IdToken::HMAC_ALGORITHM.match?(it) } },
           "an HS* id_token can be forged by anyone who holds the client_secret"]
        ].freeze

        def self.list(options, development:)
          RULES.filter_map do |option, weakens, reason|
            Entry.new(option:, reason:) if weakens.call(options, development)
          end.freeze
        end
      end
    end
  end
end
