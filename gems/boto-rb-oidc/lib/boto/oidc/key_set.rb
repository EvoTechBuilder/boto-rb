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

      # clock is a callable returning seconds; the monotonic one keeps wall-clock jumps out of the interval.
      def initialize(http:, jwks_uri:, refresh_interval: DEFAULT_REFRESH_INTERVAL, clock: MONOTONIC_CLOCK)
        @http = http
        @jwks_uri = jwks_uri.to_s
        @refresh_interval = refresh_interval
        @clock = clock
        @keys = EMPTY_KEYS
        @single_key = nil
        @last_attempt = nil
        @pending = nil
      end

      # The only key a token without kid may use; nil when the JWKS has zero or several signing keys.
      attr_reader :single_key

      # The hit path is a plain Hash lookup: no allocation, no HTTP.
      def key(kid)
        @keys[kid] || refresh_for(kid)
      end

      def refresh!
        @pending ? @pending.wait : fetch_once
        nil
      end

      private

      # Another fiber is already fetching: wait for its result instead of asking the provider again.
      def refresh_for(kid)
        if @pending
          @pending.wait
        elsif refresh_due?
          fetch_once
        end
        @keys[kid]
      end

      def refresh_due?
        @last_attempt.nil? || @clock.call - @last_attempt >= @refresh_interval
      end

      def fetch_once
        @pending = Async::Condition.new
        @last_attempt = @clock.call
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

        @keys, @single_key = build(response.body)
      rescue StandardError
        nil
      end

      # Core 10.1: kid may be absent only when there is a single signing key, so that key is kept apart too.
      def build(body)
        entries = Array(body.fetch("keys")).filter_map { |jwk| signing_entry(jwk) }
        [table(entries), (entries.first.last if entries.one?)]
      end

      def table(entries)
        entries.each_with_object({}) { |(kid, key), hash| hash[kid] = key if kid.is_a?(String) }.freeze
      end

      def signing_entry(jwk)
        return unless signing_key?(jwk)

        key = public_key(jwk)
        [jwk["kid"], key] if key
      end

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
