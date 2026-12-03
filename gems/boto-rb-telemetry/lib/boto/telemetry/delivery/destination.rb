# frozen_string_literal: true

module Boto
  module Telemetry
    module Delivery
      # Picks where the batches of a process go: the transport given by a test or benchmark, the gateway of the same
      # process in development, the gateway over HTTP when BOTO_MONITOR_URL is set, or nowhere (nil).
      class Destination
        URL_KEY = "BOTO_MONITOR_URL"
        TOKEN_KEY = "BOTO_MONITOR_TOKEN"
        INTERVAL_KEY = "BOTO_MONITOR_INTERVAL"
        DEVELOPMENT = "development"
        # Development shows the requests almost live; the gateway is in the same process, so nothing is serialized.
        DEVELOPMENT_INTERVAL = 2
        IN_PROCESS = ->(batch) { InProcess.deliver(batch) }

        def initialize(env:, env_name:, transport: nil)
          @env = env || {}
          @env_name = env_name
          @transport = transport
          @url = @env[URL_KEY]
          @token = @env[TOKEN_KEY]
          @interval = interval_from(@env[INTERVAL_KEY])
          check_token! if @url
        end

        # nil when nothing is collected for this process.
        def build
          return LocalSender.new(interval: @interval, transport: @transport) if @transport
          return LocalSender.new(interval: DEVELOPMENT_INTERVAL, transport: IN_PROCESS) if @env_name == DEVELOPMENT
          return Sender.new(url: @url, token: @token, interval: @interval) if @url

          nil
        end

        private

        def interval_from(raw)
          return Sender::DEFAULT_INTERVAL if raw.nil? || raw.empty?

          Float(raw, exception: false) ||
            raise(ArgumentError, "#{INTERVAL_KEY} must be a number of seconds, got #{raw.inspect}")
        end

        def check_token!
          return unless @token.nil? || @token.empty?

          raise ArgumentError, "#{TOKEN_KEY} is required when #{URL_KEY} is set"
        end
      end
    end
  end
end
