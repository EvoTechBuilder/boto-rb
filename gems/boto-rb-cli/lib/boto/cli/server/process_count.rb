# frozen_string_literal: true

require "etc"

module Boto
  module CLI
    class Server
      # Resolves how many processes serve production: --processes, then BOTO_PROCESSES, then the default.
      class ProcessCount
        ENV_VARIABLE = "BOTO_PROCESSES"
        AUTO = "auto"
        SINGLE = 1
        # Positive integers only: "0", "-1", "1.5" and "abc" are rejected.
        INTEGER_FORMAT = /\A[1-9]\d*\z/

        def self.resolve(option:, env:, reloading:, default:, processor_count: -> { Etc.nprocessors })
          count = parse(option || env[ENV_VARIABLE] || default, processor_count)
          reloading ? SINGLE : count
        end

        def self.parse(value, processor_count)
          return processor_count.call if value == AUTO
          raise Error, %(invalid processes "#{value}" (a positive integer or auto)) unless INTEGER_FORMAT.match?(value)

          value.to_i
        end

        private_class_method :parse
      end
    end
  end
end
