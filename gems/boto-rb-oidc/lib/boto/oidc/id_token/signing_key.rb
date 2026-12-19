# frozen_string_literal: true

module Boto
  module Oidc
    class IdToken
      # Picks the key that checks a JWS: the client_secret for HS*, else the KeySet key named by kid, or its only key
      # for the algorithm when the header has no kid. Nil means no key fits, and the caller refuses the token.
      class SigningKey
        # OIDC Core 10.1: the MAC key is the client_secret, so a JWKS key can never be the HMAC secret.
        HMAC_ALGORITHM = /\AHS(?:256|384|512)\z/

        def initialize(key_set:, client_secret:)
          @key_set = key_set
          @client_secret = client_secret
        end

        def key_for(header)
          return @client_secret if HMAC_ALGORITHM.match?(header["alg"])

          kid = header["kid"]
          kid.is_a?(String) ? @key_set.key(kid) : @key_set.single_key(header["alg"])
        end
      end
    end
  end
end
