# frozen_string_literal: true

require "async/promise"

module Boto
  module OAuth2
    # Client credentials with a token cache. One request to the token endpoint is in flight per process: the fibers
    # that ask meanwhile wait for it, and they get its error too, so a failure is not retried by each of them.
    class Client
      DEFAULT_REFRESH_BEFORE = 60

      def initialize(token_request:, scopes: [], refresh_before: DEFAULT_REFRESH_BEFORE, clock: Time)
        @token_request = token_request
        @scopes = scopes.map(&:to_s).freeze
        @refresh_before = refresh_before
        @clock = clock
        @tokens = nil
        @pending = nil
      end

      def token
        return @tokens.access_token if fresh?

        (@pending || start_refresh).wait
      end

      # Hides the token and the client secret, which the token request holds.
      def inspect = "#<#{self.class} scopes=#{@scopes.inspect}>"

      private

      def fresh?
        expires_at = @tokens&.expires_at
        !expires_at.nil? && @clock.now < expires_at - @refresh_before
      end

      def start_refresh
        pending = @pending = Async::Promise.new
        refresh_into(pending)
        pending
      end

      # A token without expires_at is never cached, so every call asks the provider again.
      def refresh_into(pending)
        @tokens = @token_request.client_credentials(scopes: @scopes)
        pending.resolve(@tokens.access_token)
      rescue StandardError => e
        pending.reject(e)
      ensure
        @pending = nil
        pending.cancel
      end
    end
  end
end
