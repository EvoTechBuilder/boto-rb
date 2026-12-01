# frozen_string_literal: true

module Boto
  module Plugins
    class RateLimit < Boto::Plugin
      # Counts requests per key for one endpoint, on the store of the rate_limit plugin.
      # The key is hashed before it reaches the store, so raw values (an e-mail, a user id) never sit in it.
      class EndpointLimiter
        attr_reader :limit, :period, :scope

        def initialize(store:, limit:, period:, scope:)
          @store = store
          @limit = limit
          @period = period
          @scope = scope
          @prefix = "endpoint:#{scope}:".freeze
        end

        # Raises TooManyRequests once the key passes the limit in the current window; returns nil otherwise.
        def check!(key)
          count, reset_in = @store.increment(store_key(key), @period)
          raise Boto::Error::TooManyRequests.new(reset_in) if count > @limit

          nil
        end

        private

        def store_key(key)
          @prefix + Boto::Security::Secrets.digest(key.to_s).unpack1("H*")
        end
      end
    end
  end
end
