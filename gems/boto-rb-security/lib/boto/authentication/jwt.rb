# frozen_string_literal: true

require "jwt"
require "openssl"

module Boto
  class Authentication
    # Bearer JWT scheme: the token must pass signature, exp, iss and aud before #authenticate gets the claims.
    class Jwt < Authentication
      NONE_ALGORITHM = "none"
      PUBLIC_KEY_ISSUE_ERROR = "this :jwt verifies with a public key and cannot issue tokens; " \
                               "pass private_key: to Boto::Security::Token.issue"
      REQUIRED_CLAIMS = ["exp"].freeze
      # Minimum secret size per HMAC algorithm (RFC 7518 section 3.2: the key is as long as the hash output).
      MIN_SECRET_BYTES = { "HS256" => 32, "HS384" => 48, "HS512" => 64 }.freeze
      DEFAULT_REALM = "Boto"
      SECURITY_SCHEME = { "type" => "http", "scheme" => "bearer", "bearerFormat" => "JWT" }.freeze

      def call(env)
        load!
        claims = verified_claims(env)
        authenticate(claims) if claims
      end

      # Default principal: the verified claims with symbol keys, frozen.
      def authenticate(claims) = claims.transform_keys(&:to_sym).freeze

      # Signs with the same secret and algorithm that verify; a public key cannot sign, so it is refused.
      def issue(claims, expires_in:)
        raise ArgumentError, PUBLIC_KEY_ISSUE_ERROR unless @signable

        load!
        Boto::Security::Token.issue(claims, expires_in: expires_in, algorithm: algorithm, secret: @key,
                                            issuer: issuer, audience: audience)
      end

      private

      attr_reader :key, :issuer, :audience

      def configure(algorithms:, secret: nil, public_key: nil, issuer: nil, audience: nil, leeway: 0,
                    realm: DEFAULT_REALM)
        @algorithms = validate_algorithms(algorithms)
        raise ArgumentError, "informe secret ou public_key, exatamente um" if secret.nil? == public_key.nil?

        @secret_source = secret
        @public_key_source = public_key
        @signable = !secret.nil?
        @issuer = Boto::Security::Secrets.frozen_copy(issuer)
        @audience = Boto::Security::Secrets.frozen_copy(audience)
        @decode_options = build_decode_options(validate_leeway(leeway))
        @challenge = %(Bearer realm="#{Boto::Security::Secrets.frozen_copy(realm)}").freeze
        @security_scheme = SECURITY_SCHEME
      end

      def load_secrets
        @key = load_key(@secret_source, @public_key_source)
      end

      def algorithm = @algorithms.first

      # Rescues only the protocol failures: an error raised by #authenticate must not turn into a 401.
      def verified_claims(env)
        token = bearer_token(env)
        return unless token

        payload, _header = JWT.decode(token, @key, true, @decode_options)
        payload
      rescue JWT::DecodeError
        nil
      end

      def validate_algorithms(algorithms)
        unless algorithms.is_a?(Array) && !algorithms.empty? && algorithms.all?(String)
          raise ArgumentError, "algorithms deve ser um Array não vazio de Strings"
        end
        raise ArgumentError, "o algoritmo 'none' não é aceito" if algorithms.any? { it.casecmp?(NONE_ALGORITHM) }

        Boto::Security::Secrets.frozen_copy(algorithms)
      end

      def load_key(secret, public_key)
        secret ? frozen_secret(secret) : parse_public_key(Boto::Security::Secrets.resolve(public_key))
      end

      def frozen_secret(secret)
        value = Boto::Security::Secrets.resolve(secret)
        raise ArgumentError, "secret deve ser uma String não vazia" unless value.is_a?(String) && !value.empty?

        check_secret_size(value)
        Boto::Security::Secrets.frozen_copy(value)
      end

      # Names only the size: the secret itself never reaches the message.
      def check_secret_size(value)
        minimum = required_secret_bytes
        return if value.bytesize >= minimum

        raise ArgumentError, "secret de :jwt deve ter pelo menos #{minimum} bytes " \
                             "para os algoritmos #{@algorithms.join(', ')}"
      end

      # The strongest HMAC in the list sets the bar; without an HMAC algorithm there is no minimum.
      def required_secret_bytes
        @algorithms.filter_map { MIN_SECRET_BYTES[it] }.max || 0
      end

      def parse_public_key(key)
        key.is_a?(String) ? OpenSSL::PKey.read(key) : key
      end

      def validate_leeway(leeway)
        raise ArgumentError, "leeway deve ser um Integer >= 0" unless leeway.is_a?(Integer) && leeway >= 0

        leeway
      end

      def build_decode_options(leeway)
        {
          algorithms: @algorithms,
          leeway: leeway,
          iss: @issuer,
          verify_iss: !@issuer.nil?,
          aud: @audience,
          verify_aud: !@audience.nil?,
          required_claims: REQUIRED_CLAIMS
        }.freeze
      end
    end
  end
end
