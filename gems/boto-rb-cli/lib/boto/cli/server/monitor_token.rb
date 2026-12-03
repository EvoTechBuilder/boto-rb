# frozen_string_literal: true

require "securerandom"

module Boto
  module CLI
    class Server
      # Development on a host other than loopback lets the network reach the monitor ingest, which takes batches
      # without a token in that environment. The run gives its projects a fresh token unless one is already defined.
      class MonitorToken
        VARIABLE = "BOTO_MONITOR_TOKEN"
        LOOPBACK_HOSTS = %w[localhost ::1].freeze
        LOOPBACK_IPV4 = /\A127\.\d+\.\d+\.\d+\z/
        TOKEN_BYTES = 32
        DEFAULT_GENERATOR = -> { SecureRandom.hex(TOKEN_BYTES) }

        def initialize(generator: DEFAULT_GENERATOR)
          @generator = generator
        end

        # sources: the value hashes that may define the variable (process env, solution and project .env files).
        # Returns the variables to add to the process env, empty when the host is loopback or a token is defined.
        def variables(host:, sources:)
          return {} if loopback?(host) || sources.any? { set?(_1) }

          { VARIABLE => @generator.call }
        end

        private

        def loopback?(host)
          LOOPBACK_HOSTS.include?(host) || LOOPBACK_IPV4.match?(host)
        end

        # An empty value counts as unset, the same as the gateway's own check.
        def set?(values)
          !values[VARIABLE].to_s.empty?
        end
      end
    end
  end
end
