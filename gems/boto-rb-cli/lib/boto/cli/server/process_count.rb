# frozen_string_literal: true

require "etc"

module Boto
  module CLI
    class Server
      # Resolves how many processes serve production: --processes, then BOTO_PROCESSES, then the default.
      # auto takes the CPU count, or the container's CPU quota when it is lower.
      class ProcessCount
        ENV_VARIABLE = "BOTO_PROCESSES"
        AUTO = "auto"
        SINGLE = 1
        # Positive integers only: "0", "-1", "1.5" and "abc" are rejected.
        INTEGER_FORMAT = /\A[1-9]\d*\z/

        def self.resolve(option:, env:, reloading:, default:, processor_count: -> { Etc.nprocessors },
                         cpu_quota: -> { CgroupQuota.cpus })
          count = parse(option || env[ENV_VARIABLE] || default, processor_count, cpu_quota)
          reloading ? SINGLE : count
        end

        def self.parse(value, processor_count, cpu_quota)
          return auto_count(processor_count, cpu_quota) if value == AUTO
          raise Error, %(invalid processes "#{value}" (a positive integer or auto)) unless INTEGER_FORMAT.match?(value)

          value.to_i
        end

        def self.auto_count(processor_count, cpu_quota)
          [[processor_count.call, cpu_quota.call].compact.min, SINGLE].max
        end

        private_class_method :parse, :auto_count
      end
    end
  end
end
