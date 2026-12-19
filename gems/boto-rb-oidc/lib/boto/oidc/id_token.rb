# frozen_string_literal: true

require "jwt"
require "rack/utils"

module Boto
  module Oidc
    # Checks the id_token of a login: the signature by the provider's keys, then the claims OIDC Core asks for.
    # Every failure raises LoginError with a short reason, never the token itself.
    class IdToken
      DEFAULT_ALGORITHMS = %w[RS256].freeze
      DEFAULT_TRUSTED_AUDIENCES = [].freeze
      # The algorithms the JWKS keys sign with. "none" is never accepted; HS* is apart, with the client_secret only.
      ASYMMETRIC_ALGORITHM = /\A(?:RS|PS|ES)(?:256|384|512)\z|\AEdDSA\z/
      HMAC_ALGORITHM = SigningKey::HMAC_ALGORITHM
      BITS_PER_BYTE = 8
      DEFAULT_LEEWAY = 30
      # OIDC Core 2: sub is a case-sensitive string of at most 255 ASCII characters.
      SUBJECT_FORMAT = /\A[\x20-\x7E]{1,255}\z/
      COMPACT_SEPARATOR = "."
      # A JWE in compact form has five parts; a JWS has three.
      JWE_PARTS = 5
      # The Boto checks run below, with the injected clock; the gem's own time checks would read Time.now.
      GEM_TIME_CHECKS = { verify_expiration: false, verify_not_before: false }.freeze

      # The client_secret is a key: the default inspect would print it.
      def inspect = "#<#{self.class.name}>"

      # Checked before any decode: a JWE has its own payload, which this code does not read.
      def self.encrypted?(token)
        token.is_a?(String) && token.count(COMPACT_SEPARATOR) == JWE_PARTS - 1
      end

      # The audience the token must carry: the client_id. The userinfo JWT is checked against it too.
      attr_reader :audience

      # claim_map: its require_claims are checked too; check_azp: confirms azp when there is more than one audience.
      # trusted_audiences: the other audiences a token may carry besides the client's own.
      # client_secret: the MAC key of HS256/HS384/HS512 id_tokens, never printed.
      def initialize(key_set:, issuer_check:, audience:, trusted_audiences: DEFAULT_TRUSTED_AUDIENCES,
                     algorithms: DEFAULT_ALGORITHMS, leeway: DEFAULT_LEEWAY, check_azp: true, max_age: nil,
                     claim_map: nil, client_secret: nil, clock: Time)
        @key_set = key_set
        @issuer_check = issuer_check
        @audience = validate_audience(audience)
        @trusted_audiences = validate_trusted_audiences(trusted_audiences)
        @client_secret = validate_client_secret(client_secret)
        @signing_key = SigningKey.new(key_set:, client_secret: @client_secret)
        @algorithms = validate_algorithms(algorithms)
        @leeway = validate_seconds(leeway, :leeway)
        @max_age = max_age.nil? ? nil : validate_seconds(max_age, :max_age)
        @check_azp = check_azp
        @claim_map = claim_map
        @clock = clock
        freeze
      end

      # nonce: nil skips the nonce check; the login always passes the one it sent.
      # max_age: the request's own limit, which wins over the one given to the constructor; false skips the age check
      # (a refreshed id_token keeps the original auth_time, OIDC Core 12.2).
      # acr_values: nil accepts any acr (or none); [] requires an acr; otherwise the acr must be one of them.
      # access_token: when given, an at_hash in the token is checked against it.
      def verify(token, nonce:, auth_time_required: false, max_age: nil, acr_values: nil, access_token: nil)
        claims, algorithm = verified_claims(token)
        check_identity(claims)
        check_times(claims)
        check_nonce(claims, nonce)
        check_acr(claims, acr_values)
        check_auth_time(claims, auth_time_required, request_max_age(max_age))
        check_at_hash(claims, algorithm, access_token)
        check_required_claims(claims)
        claims
      end

      # The payload of a token signed with these keys and algorithms, with no claim checks: the userinfo JWT uses it.
      def verify_signature(token) = verified_claims(token).first

      private

      # Returns the claims and the alg from the header, the one the signature was checked with.
      def verified_claims(token)
        reject("encrypted id_token is not supported") if self.class.encrypted?(token)
        header = token_header(token)
        algorithm = header["alg"]
        reject("algorithm is not accepted") unless @algorithms.include?(algorithm)

        payload, = JWT.decode(token, verification_key(header), true, algorithms: [algorithm], **GEM_TIME_CHECKS)
        reject("payload is not an object") unless payload.is_a?(Hash)
        [payload, algorithm]
      rescue JWT::DecodeError
        reject("signature is invalid")
      end

      # Read before the signature check only to pick the key and the algorithm; the allow list still decides.
      def token_header(token)
        _payload, header = JWT.decode(token, nil, false)
        header
      rescue JWT::DecodeError
        reject("is malformed")
      end

      def verification_key(header) = @signing_key.key_for(header) || reject("signing key is unknown")

      def check_identity(claims)
        check_issuer(claims)
        check_audience(claims)
        check_subject(claims)
      end

      def check_issuer(claims)
        reject("issuer does not match") unless @issuer_check.match?(claims["iss"], claims)
      end

      def check_audience(claims)
        audiences = Array(claims["aud"])
        reject("audience does not match") unless audiences.include?(@audience)
        reject("audience has an untrusted value") unless audiences.all? { |value| accepted_audience?(value) }
        check_azp(claims) if @check_azp && (audiences.size > 1 || claims.key?("azp"))
      end

      def accepted_audience?(value)
        value == @audience || @trusted_audiences.include?(value)
      end

      def check_azp(claims)
        reject("azp does not match") unless claims["azp"] == @audience
      end

      def check_subject(claims)
        subject = claims["sub"]
        reject("sub is missing or invalid") unless subject.is_a?(String) && SUBJECT_FORMAT.match?(subject)
      end

      def check_times(claims)
        now = current_time
        reject("exp is missing or invalid") unless claims["exp"].is_a?(Integer)
        reject("has expired") if now > claims["exp"] + @leeway
        reject("iat is missing or in the future") if ahead?(claims["iat"], now)
        reject("nbf is in the future") if claims.key?("nbf") && ahead?(claims["nbf"], now)
      end

      def ahead?(value, now)
        !value.is_a?(Integer) || value - @leeway > now
      end

      def check_nonce(claims, expected)
        return if expected.nil?

        actual = claims["nonce"]
        reject("nonce does not match") unless actual.is_a?(String) && Rack::Utils.secure_compare(actual, expected)
      end

      def check_acr(claims, acr_values)
        return if acr_values.nil?

        acr = claims["acr"]
        accepted = acr.is_a?(String) && (acr_values.empty? || acr_values.include?(acr))
        reject("acr is missing or not one of the requested values") unless accepted
      end

      def request_max_age(max_age)
        return nil if max_age == false

        max_age.nil? ? @max_age : validate_seconds(max_age, :max_age)
      end

      def check_auth_time(claims, auth_time_required, max_age)
        return unless auth_time_required || max_age

        now = current_time
        auth_time = claims["auth_time"]
        reject("auth_time is missing or invalid") unless auth_time.is_a?(Integer)
        reject("auth_time is in the future") if ahead?(auth_time, now)
        reject("authentication is older than max_age") if max_age && now - auth_time > max_age + @leeway
      end

      # Without an access_token there is nothing to compare; without an at_hash, the claim is optional.
      def check_at_hash(claims, algorithm, access_token)
        at_hash = claims["at_hash"]
        return if at_hash.nil? || access_token.nil?

        reject("at_hash does not match") unless AtHash.valid?(at_hash, access_token, algorithm)
      end

      def check_required_claims(claims)
        missing = @claim_map&.missing_requirement(claims)
        reject("#{missing} claim is missing or not accepted") if missing
      end

      def current_time = @clock.now.to_i

      def reject(reason) = raise(Boto::OAuth2::LoginError, "id_token #{reason}")

      def validate_audience(audience)
        raise ArgumentError, "audience must be a non-empty String" unless audience.is_a?(String) && !audience.empty?

        audience.dup.freeze
      end

      def validate_trusted_audiences(audiences)
        unless audiences.is_a?(Array) && audiences.all?(String)
          raise ArgumentError, "trusted_audiences must be an Array of Strings"
        end

        audiences.map { |audience| audience.dup.freeze }.freeze
      end

      def validate_client_secret(secret)
        raise ArgumentError, "client_secret must be a String" unless secret.nil? || secret.is_a?(String)

        secret&.dup&.freeze
      end

      def validate_algorithms(algorithms)
        unless algorithms.is_a?(Array) && !algorithms.empty? && algorithms.all?(String)
          raise ArgumentError, "algorithms must be a non-empty Array of Strings"
        end

        algorithms.each { |algorithm| check_algorithm(algorithm) }
        algorithms.map { |algorithm| algorithm.dup.freeze }.freeze
      end

      def check_algorithm(algorithm)
        return if ASYMMETRIC_ALGORITHM.match?(algorithm)
        return check_hmac_algorithm(algorithm) if HMAC_ALGORITHM.match?(algorithm)

        raise ArgumentError, "id_token algorithm #{algorithm} is refused: use RS, PS, ES or EdDSA"
      end

      # The secret must be at least as long as the hash: a shorter MAC key weakens the signature.
      def check_hmac_algorithm(algorithm)
        raise ArgumentError, "id_token algorithm #{algorithm} needs client_secret" unless @client_secret

        minimum = hmac_minimum_bytes(algorithm)
        return if @client_secret.bytesize >= minimum

        raise ArgumentError, "id_token algorithm #{algorithm} needs a client_secret of at least #{minimum} bytes"
      end

      def hmac_minimum_bytes(algorithm) = algorithm.delete_prefix("HS").to_i / BITS_PER_BYTE

      def validate_seconds(value, option)
        raise ArgumentError, "#{option} must be an Integer >= 0" unless value.is_a?(Integer) && value >= 0

        value
      end
    end
  end
end
