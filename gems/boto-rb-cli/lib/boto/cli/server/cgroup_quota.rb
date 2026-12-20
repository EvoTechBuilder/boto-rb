# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # Reads the CPU quota of the container from cgroup v2 or v1. nil means no quota or no readable file.
      module CgroupQuota
        DEFAULT_ROOT = "/sys/fs/cgroup"
        V2_CPU_MAX = "cpu.max"
        V1_QUOTA = "cpu/cpu.cfs_quota_us"
        V1_PERIOD = "cpu/cpu.cfs_period_us"
        # cgroup v2 writes "max" in place of a quota when there is no limit.
        UNLIMITED = "max"
        V2_FIELDS = 2
        # Positive integers only: cgroup v1 writes -1 when there is no limit.
        POSITIVE_INTEGER_BASE = 10

        def self.cpus(root: DEFAULT_ROOT)
          v2_cpus(root) || v1_cpus(root)
        end

        def self.v2_cpus(root)
          fields = read(root, V2_CPU_MAX)&.split
          return unless fields&.size == V2_FIELDS && fields.first != UNLIMITED

          cpus_from(*fields)
        end

        def self.v1_cpus(root)
          cpus_from(read(root, V1_QUOTA), read(root, V1_PERIOD))
        end

        # Rounds the quota up to whole CPUs: 150000/100000 is 2 CPUs.
        def self.cpus_from(quota, period)
          quota = positive_integer(quota)
          period = positive_integer(period)
          return unless quota && period

          (quota + period - 1) / period
        end

        def self.positive_integer(text)
          number = Integer(text.to_s, POSITIVE_INTEGER_BASE, exception: false)
          number if number&.positive?
        end

        def self.read(root, relative_path)
          File.read(File.join(root, relative_path)).strip
        rescue SystemCallError
          nil
        end

        private_class_method :v2_cpus, :v1_cpus, :cpus_from, :positive_integer, :read
      end
    end
  end
end
