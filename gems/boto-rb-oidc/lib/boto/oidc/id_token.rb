# frozen_string_literal: true

require "jwt"
require "rack/utils"

module Boto
  module Oidc
    # Checks the id_token of a login: the signature by the provider's keys, then the claims OIDC Core asks for.
    # Every failure raises LoginError with a short reason, never the token itself.
    class IdToken
      DEFAULT_ALGORITHMS = %w[RS256].freeze
      # Asymmetric only: "none" and HS* (a public key used as an HMAC secret) never pass this check.
      ASYMMETRIC_ALGORITHM = /\A(?:RS|PS|ES)(?:256|384|512)\z|\AEdDSA\z/
      DEFAULT_LEEWAY = 30
      # The Boto checks run below, with the injected clock; the gem's own time checks would read Time.now.
      GEM_TIME_CHECKS = { verify_expiration: false, verify_not_before: false }.freeze

      # claim_map: its require_claims are checked too; check_azp: confirms azp when there is more than one audience.
      def initialize(key_set:, issuer_check:, audience:, algorithms: DEFAULT_ALGORITHMS, leeway: DEFAULT_LEEWAY,
                     check_azp: true, max_age: nil, claim_map: nil, clock: Time)
        @key_set = key_set
        @issuer_check = issuer_check
        @audience = validate_audience(audience)
        @algorithms = validate_algorithms(algorithms)
        @leeway = validate_seconds(leeway, :leeway)
        @max_age = max_age.nil? ? nil : validate_seconds(max_age, :max_age)
        @check_azp = check_azp
        @claim_map = claim_map
        @clock = clock
        freeze
      end

      # nonce: nil skips the nonce check; the login always passes the one it sent.
      def verify(token, nonce:, auth_time_required: false)
        claims = verified_claims(token)
        now = @clock.now.to_i
        check_issuer(claims)
        check_audience(claims)
        check_times(claims, now)
        check_nonce(claims, nonce)
        check_auth_time(claims, now, auth_time_required || !@max_age.nil?)
        check_required_claims(claims)
        claims
      end

      private

      def verified_claims(token)
        header = token_header(token)
        algorithm = header["alg"]
        reject("algorithm is not accepted") unless @algorithms.include?(algorithm)

        payload, = JWT.decode(token, signing_key(header["kid"]), true, algorithms: [algorithm], **GEM_TIME_CHECKS)
        reject("payload is not an object") unless payload.is_a?(Hash)
        payload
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

      def signing_key(kid)
        key = kid.is_a?(String) ? @key_set.key(kid) : @key_set.single_key
        key || reject("signing key is unknown")
      end

      def check_issuer(claims)
        reject("issuer does not match") unless @issuer_check.match?(claims["iss"], claims)
      end

      def check_audience(claims)
        audiences = Array(claims["aud"])
        reject("audience does not match") unless audiences.include?(@audience)
        check_azp(claims) if @check_azp && (audiences.size > 1 || claims.key?("azp"))
      end

      def check_azp(claims)
        reject("azp does not match") unless claims["azp"] == @audience
      end

      def check_times(claims, now)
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

      def check_auth_time(claims, now, required)
        return unless required

        auth_time = claims["auth_time"]
        reject("auth_time is missing or invalid") unless auth_time.is_a?(Integer)
        reject("auth_time is in the future") if ahead?(auth_time, now)
        reject("authentication is older than max_age") if @max_age && now - auth_time > @max_age + @leeway
      end

      def check_required_claims(claims)
        missing = @claim_map&.missing_requirement(claims)
        reject("#{missing} claim is missing or not accepted") if missing
      end

      def reject(reason) = raise(Boto::OAuth2::LoginError, "id_token #{reason}")

      def validate_audience(audience)
        raise ArgumentError, "audience must be a non-empty String" unless audience.is_a?(String) && !audience.empty?

        audience.dup.freeze
      end

      def validate_algorithms(algorithms)
        unless algorithms.is_a?(Array) && !algorithms.empty? && algorithms.all?(String)
          raise ArgumentError, "algorithms must be a non-empty Array of Strings"
        end

        refused = algorithms.grep_v(ASYMMETRIC_ALGORITHM)
        raise ArgumentError, "id_token algorithm #{refused.first} is refused: use RS, PS, ES or EdDSA" if refused.any?

        algorithms.map { |algorithm| algorithm.dup.freeze }.freeze
      end

      def validate_seconds(value, option)
        raise ArgumentError, "#{option} must be an Integer >= 0" unless value.is_a?(Integer) && value >= 0

        value
      end
    end
  end
end
