# frozen_string_literal: true

require "jwt"
require "openssl"
require "securerandom"

module Boto
  module Security
    # Tokens the project issues itself: opaque random strings and JWTs signed the way the :jwt scheme verifies them.
    module Token
      DEFAULT_BYTES = 32
      NONE_ALGORITHM = "none"

      class << self
        def random(bytes = DEFAULT_BYTES)
          raise ArgumentError, "bytes must be a positive Integer" unless positive_integer?(bytes)

          SecureRandom.urlsafe_base64(bytes)
        end

        # expires_in is required: a token that never expires is never issued.
        def issue(claims, expires_in:, algorithm:, secret: nil, private_key: nil,
                  issuer: nil, audience: nil, clock: Time)
          validate_issue_arguments(claims, expires_in, algorithm)
          key = signing_key(secret, private_key)
          JWT.encode(payload(claims, clock.now.to_i, expires_in, issuer, audience), key, algorithm)
        end

        private

        def validate_issue_arguments(claims, expires_in, algorithm)
          raise ArgumentError, "claims must be a Hash" unless claims.is_a?(Hash)
          raise ArgumentError, "expires_in must be a positive Integer" unless positive_integer?(expires_in)
          raise ArgumentError, "algorithm must be a String" unless algorithm.is_a?(String)
          raise ArgumentError, "algorithm 'none' is not allowed" if algorithm.casecmp?(NONE_ALGORITHM)
        end

        def signing_key(secret, private_key)
          raise ArgumentError, "pass exactly one of secret: or private_key:" if secret.nil? == private_key.nil?

          secret || parse_private_key(private_key)
        end

        def parse_private_key(private_key)
          private_key.is_a?(String) ? OpenSSL::PKey.read(private_key) : private_key
        end

        # Registered claims are written last, so the caller's iat/exp cannot override the expiration.
        def payload(claims, now, expires_in, issuer, audience)
          registered = { "iat" => now, "exp" => now + expires_in }
          registered["iss"] = issuer if issuer
          registered["aud"] = audience if audience
          claims.transform_keys(&:to_s).merge(registered)
        end

        def positive_integer?(value) = value.is_a?(Integer) && value.positive?
      end
    end
  end
end
