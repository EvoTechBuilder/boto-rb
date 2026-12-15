# frozen_string_literal: true

require "openssl"
require "securerandom"

module Boto
  module Security
    # One secret, one key per purpose: a token signed for sessions never verifies as a snapshot.
    module SecretKey
      class Missing < StandardError; end

      ENV_NAME = "BOTO_SECRET_KEY"
      SALT = "boto"
      LENGTH = 32
      DEVELOPMENT = "development"
      GENERATE_HINT = "generate one with: ruby -rsecurerandom -e 'puts SecureRandom.hex(32)'"
      GENERATE = -> { SecureRandom.hex(32) }
      CREDENTIALS_KEY = :secret_key
      MISSING_MESSAGE = "#{ENV_NAME} (or #{CREDENTIALS_KEY} in the project's credentials) " \
                        "is required outside development: #{GENERATE_HINT}"

      # The project's secret: from env, then from its credentials. Without either, development gets a random secret
      # (valid until the process restarts); any other environment fails the boot.
      def self.secret(env:, environment:, credentials: nil, generate: GENERATE)
        value = env[ENV_NAME]
        return value unless value.nil? || value.empty?

        stored = credentials&.dig(CREDENTIALS_KEY)
        return stored if stored.is_a?(String) && !stored.empty?
        return generate.call if environment.to_s == DEVELOPMENT

        raise Missing, MISSING_MESSAGE
      end

      def self.subkey(purpose, secret:)
        raise ArgumentError, "secret must have at least #{LENGTH} bytes" if secret.to_s.bytesize < LENGTH

        OpenSSL::KDF.hkdf(secret, salt: SALT, info: purpose.to_s, length: LENGTH, hash: "SHA256")
      end
    end
  end
end
