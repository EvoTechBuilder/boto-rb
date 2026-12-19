# frozen_string_literal: true

module Boto
  module Security
    # Counts the failed password attempts per client IP in fixed windows. Once a client reaches the limit, its
    # requests are refused before the password check, which with scrypt costs tens of milliseconds of CPU and blocks
    # the reactor. Counts live in this process only and are lost on restart.
    class LoginThrottle
      LIMIT = 10
      PERIOD = 60
      MAX_CLIENTS = 10_000
      MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

      # An app usually sits behind an ingress on the private network, so those hops count as proxies.
      def initialize(limit: LIMIT, period: PERIOD, clock: MONOTONIC,
                     client_ip: Boto::ClientIp.new(trusted_proxies: Boto::ClientIp::PRIVATE_NETWORKS))
        @limit = limit
        @period = period
        @clock = clock
        @client_ip = client_ip
        @mutex = Mutex.new
        @window = nil
        @failures = {}
      end

      # The whole seconds until the client may try again, or nil when it may try now.
      def retry_after(env)
        now = @clock.call
        @mutex.synchronize do
          roll(now)
          (@period - (now % @period)).ceil if @failures.fetch(@client_ip.call(env), 0) >= @limit
        end
      end

      def failed(env)
        now = @clock.call
        key = @client_ip.call(env)
        @mutex.synchronize do
          roll(now)
          @failures.shift if !@failures.key?(key) && @failures.size >= MAX_CLIENTS
          @failures[key] = @failures.fetch(key, 0) + 1
        end
      end

      private

      def roll(now)
        window = (now / @period).floor
        return if window == @window

        @window = window
        @failures.clear
      end
    end
  end
end
