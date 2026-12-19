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
        @last_attempt = nil
        @pending = nil
      end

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
        @keys = build(response.body) if response.status == HTTP_OK
      rescue StandardError
        nil
      end

      def build(body)
        Array(body.fetch("keys")).each_with_object({}) { |jwk, table| add_key(table, jwk) }.freeze
      end

      def add_key(table, jwk)
        return unless signing_key?(jwk)

        key = public_key(jwk)
        table[jwk["kid"]] = key if key
      end

      def signing_key?(jwk)
        jwk.is_a?(Hash) && jwk["kid"].is_a?(String) && [nil, SIGNATURE_USE].include?(jwk["use"]) &&
          SIGNING_KEY_TYPES.include?(jwk["kty"])
      end

      def public_key(jwk)
        JWT::JWK.import(jwk).public_key
      rescue JWT::JWKError
        nil
      end
    end
  end
end
