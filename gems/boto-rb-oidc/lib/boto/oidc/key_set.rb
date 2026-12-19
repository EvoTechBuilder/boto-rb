# frozen_string_literal: true

require "jwt"

module Boto
  module Oidc
    # The provider's signing keys by kid. A refresh swaps the whole frozen table: readers never see a half-built one.
    class KeySet
      DEFAULT_REFRESH_INTERVAL = 60
      SIGNATURE_USE = "sig"
      SIGNING_KEY_TYPES = %w[RSA EC].freeze
      JWKS_HEADERS = { "accept" => "application/json" }.freeze
      HTTP_OK = 200
      EMPTY_KEYS = {}.freeze
      MONOTONIC_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      RSA_FAMILY = "RSA"
      # The key family each JWS algorithm verifies with: RSA, or the EC curve.
      FAMILY_BY_ALGORITHM = {
        "RS256" => RSA_FAMILY, "RS384" => RSA_FAMILY, "RS512" => RSA_FAMILY,
        "PS256" => RSA_FAMILY, "PS384" => RSA_FAMILY, "PS512" => RSA_FAMILY,
        "ES256" => "P-256", "ES384" => "P-384", "ES512" => "P-521", "ES256K" => "secp256k1"
      }.freeze

      # clock is a callable returning seconds; the monotonic one keeps wall-clock jumps out of the interval.
      def initialize(http:, jwks_uri:, refresh_interval: DEFAULT_REFRESH_INTERVAL, clock: MONOTONIC_CLOCK)
        @http = http
        @jwks_uri = jwks_uri.to_s
        @refresh_interval = refresh_interval
        @clock = clock
        @keys = EMPTY_KEYS
        @single_keys = EMPTY_KEYS
        @last_attempt = nil
        @pending = nil
      end

      # The only key a token without kid may use for its algorithm; nil when the JWKS has zero or several signing
      # keys of that family. A plain Hash lookup: no allocation and never HTTP, so a keyless token cannot make the app
      # ask the provider; the keys are loaded when the provider loads.
      def single_key(algorithm)
        @single_keys[FAMILY_BY_ALGORITHM[algorithm]]
      end

      # The hit path is a plain Hash lookup: no allocation, no HTTP.
      def key(kid)
        @keys[kid] || refresh_for(kid)
      end

      # The load's read. It does not count for the interval, which only limits the reads that unknown kids cause:
      # a provider may rotate its key a moment after the load (the conformance suite does it in under a second).
      def refresh!
        @pending ? @pending.wait : fetch_once
        nil
      end

      private

      # Another fiber is already fetching: wait for its result instead of asking the provider again. A token can make
      # the app read the JWKS at most once per interval, whatever kids it invents.
      def refresh_for(kid)
        if @pending
          @pending.wait
        elsif refresh_due?
          @last_attempt = @clock.call
          fetch_once
        end
        @keys[kid]
      end

      def refresh_due?
        @last_attempt.nil? || @clock.call - @last_attempt >= @refresh_interval
      end

      def fetch_once
        @pending = Async::Condition.new
        load_keys
      ensure
        pending = @pending
        @pending = nil
        pending&.signal(nil)
      end

      # A failed or malformed JWKS keeps the keys in use. The attempt time is already recorded, so no retry at once.
      def load_keys
        response = @http.get(@jwks_uri, headers: JWKS_HEADERS)
        return unless response.status == HTTP_OK

        @keys, @single_keys = build(response.body)
      rescue StandardError
        nil
      end

      # Core 10.1: kid may be absent only when one key can check the token. The OpenID conformance suite reads that
      # per algorithm (one RSA key and one P-256 key are each unambiguous), so the lone key of each family is kept.
      def build(body)
        entries = Array(body.fetch("keys")).filter_map { |jwk| signing_entry(jwk) }
        [table(entries), single_keys(entries)]
      end

      def table(entries)
        entries.each_with_object({}) { |(kid, _family, key), hash| hash[kid] = key if kid.is_a?(String) }.freeze
      end

      def single_keys(entries)
        entries.group_by { |_kid, family, _key| family }
               .filter_map { |family, keys| [family, keys.first.last] if keys.one? }
               .to_h.freeze
      end

      def signing_entry(jwk)
        return unless signing_key?(jwk)

        key = public_key(jwk)
        [jwk["kid"], family(jwk), key] if key
      end

      def family(jwk) = jwk["kty"] == RSA_FAMILY ? RSA_FAMILY : jwk["crv"]

      def signing_key?(jwk)
        jwk.is_a?(Hash) && [nil, SIGNATURE_USE].include?(jwk["use"]) && SIGNING_KEY_TYPES.include?(jwk["kty"])
      end

      def public_key(jwk)
        JWT::JWK.import(jwk).public_key
      rescue JWT::JWKError
        nil
      end
    end
  end
end
