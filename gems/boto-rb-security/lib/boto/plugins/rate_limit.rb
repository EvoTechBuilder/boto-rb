# frozen_string_literal: true

module Boto
  module Plugins
    # Limits how many requests a client key may make per fixed window. The default key is the
    # client IP, which X-Forwarded-For can only change when the direct peer is a trusted proxy.
    class RateLimit < Boto::Plugin
      scope :endpoint

      DEFAULT_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }.freeze
      HEALTH_CHECK_NAME = :rate_limit_store
      LIMIT_HEADER = "ratelimit-limit"
      REMAINING_HEADER = "ratelimit-remaining"
      RESET_HEADER = "ratelimit-reset"

      def call(env, app)
        count, reset_in = begin
          @store.increment(client_key(env), @period)
        rescue Boto::Error => e
          return e.to_response
        end

        status, headers, body = count > @limit ? too_many_requests(reset_in) : app.call(env)
        [status, with_rate_headers(headers, count, reset_in), body]
      end

      def stop
        @store.close if @store.respond_to?(:close)
      end

      # The store adds its own statuses (a Redis store with on_error: :deny answers 503).
      def error_statuses
        [Boto::Error::TooManyRequests::STATUS, *store_error_statuses]
      end

      # Only stores that implement healthy? (the Redis one) add a check; the memory store has nothing to probe.
      def health_checks
        return {}.freeze unless @store.respond_to?(:healthy?)

        { HEALTH_CHECK_NAME => -> { @store.healthy? } }
      end

      # Built at boot by the core for an endpoint's own limit; shares this plugin's store.
      def endpoint_limiter(limit:, period:, scope:)
        EndpointLimiter.new(
          store: @store,
          limit: positive_integer!(limit, :limit),
          period: positive_integer!(period, :period),
          scope: non_empty_string!(scope, :scope)
        )
      end

      # The trusted_proxies given to this plugin, or nil: the project's rule (app.trusted_proxies) applies then.
      def client_ip = @explicit_client_ip

      # Runs at boot, when the app exists: takes the rule the app resolved (this plugin's own, else the project's).
      def attach(app)
        @client_ip = app.client_ip if app.respond_to?(:client_ip) && app.client_ip
      end

      private

      def non_empty_string!(value, name)
        return value if value.is_a?(String) && !value.empty?

        raise ArgumentError, "#{name} must be a non-empty String, got #{value.inspect}"
      end

      def store_error_statuses
        @store.respond_to?(:error_statuses) ? @store.error_statuses : []
      end

      # Until attach, the private networks are trusted, the same default the project's rule has.
      def configure(limit:, period:, key: nil, trusted_proxies: nil, store: nil, clock: nil, max_keys: nil)
        @limit = positive_integer!(limit, :limit)
        @period = positive_integer!(period, :period)
        @key = callable_key!(key)
        @explicit_client_ip = trusted_proxies && Boto::ClientIp.new(trusted_proxies: trusted_proxies)
        @client_ip = @explicit_client_ip || Boto::ClientIp.new(trusted_proxies: Boto::ClientIp::PRIVATE_NETWORKS)
        @store = build_store(store, clock, max_keys)
      end

      def build_store(store, clock, max_keys)
        unless store
          return MemoryStore.new(clock: clock || DEFAULT_CLOCK,
                                 max_keys: max_keys || MemoryStore::DEFAULT_MAX_KEYS)
        end

        raise ArgumentError, "max_keys only applies to the default store" unless max_keys.nil?

        store
      end

      def positive_integer!(value, name)
        return value if value.is_a?(Integer) && value.positive?

        raise ArgumentError, "#{name} must be a positive Integer, got #{value.inspect}"
      end

      def callable_key!(key)
        return key if key.nil? || key.respond_to?(:call)

        raise ArgumentError, "key must be nil or a callable, got #{key.inspect}"
      end

      def too_many_requests(reset_in)
        Boto::Error::TooManyRequests.new(reset_in).to_response
      end

      def with_rate_headers(headers, count, reset_in)
        headers = headers.dup if headers.frozen?
        headers[LIMIT_HEADER] = @limit.to_s
        headers[REMAINING_HEADER] = [@limit - count, 0].max.to_s
        headers[RESET_HEADER] = reset_in.to_s
        headers
      end

      def client_key(env)
        @key ? @key.call(env) : @client_ip.call(env)
      end
    end
  end
end
