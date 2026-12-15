# frozen_string_literal: true

module Boto
  module Telemetry
    module Metrics
      # Reads the runtime figures of one batch: CPU, memory, container limits, GC and the database pool.
      # The monitor agent calls it once per batch (about every 10 s), never per request.
      class Runtime
        # /proc/self/statm reports pages; Linux uses 4 KiB pages on the platforms the Boto runs on.
        PAGE_SIZE = 4096
        KIBIBYTE = 1024
        CGROUP_MEMORY_CURRENT = "memory.current"
        CGROUP_MEMORY_MAX = "memory.max"
        CGROUP_CPU_MAX = "cpu.max"
        STATM_PATH = %w[self statm].freeze
        LINUX = RUBY_PLATFORM.include?("linux")
        CPU_CLOCK = -> { Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) }
        GC_COUNT = -> { GC.count }
        NO_POOL = -> {}
        # Off Linux there is no /proc, so the RSS comes from ps. On Linux /proc is always there, so ps is skipped.
        DEFAULT_PS = lambda do |pid|
          IO.popen(["ps", "-o", "rss=", "-p", pid.to_s], err: File::NULL, &:read) unless LINUX
        end

        # Counts the growth of a value between two reads; the first read only stores the base.
        class Delta
          def initialize(zero)
            @zero = zero
            @last = nil
          end

          def call(value)
            last = @last
            @last = value
            last.nil? ? @zero : value - last
          end
        end

        def initialize(cgroup_root: "/sys/fs/cgroup", proc_root: "/proc", ps: DEFAULT_PS, cpu_clock: CPU_CLOCK,
                       pid: Process.pid, gc: GC_COUNT, pool: NO_POOL)
          @cgroup_root = cgroup_root
          @proc_root = proc_root
          @ps = ps
          @pid = pid
          @gc = gc
          @pool = pool
          @cpu_delta = Delta.new(0.0)
          @cpu_clock = cpu_clock
          @gc_delta = Delta.new(0)
        end

        def read
          memory, memory_source = read_memory
          {
            cpu: @cpu_delta.call(@cpu_clock.call),
            memory: memory,
            memory_source: memory_source,
            memory_limit: cgroup_integer(CGROUP_MEMORY_MAX),
            cpu_limit: cpu_limit,
            gc_count: @gc_delta.call(@gc.call),
            pool: @pool.call
          }
        end

        private

        # The cgroup total counts the copy-on-write pages once. Summing the RSS of each forked worker would
        # count the shared memory several times, so the cgroup is preferred whenever it exists.
        def read_memory
          cgroup = cgroup_integer(CGROUP_MEMORY_CURRENT)
          return [cgroup, "cgroup"] if cgroup

          process = process_memory
          process ? [process, "process"] : [nil, nil]
        end

        def process_memory
          statm_memory || ps_memory
        end

        def statm_memory
          fields = read_file(File.join(@proc_root, *STATM_PATH))&.split
          pages = Integer(fields[1].to_s, exception: false) if fields
          pages * PAGE_SIZE if pages
        end

        def ps_memory
          kilobytes = Integer(@ps.call(@pid).to_s.strip, exception: false)
          kilobytes * KIBIBYTE if kilobytes
        rescue SystemCallError
          nil
        end

        # "<quota> <period>" in microseconds; "max" means no limit.
        def cpu_limit
          quota, period = read_file(File.join(@cgroup_root, CGROUP_CPU_MAX))&.split
          quota = Float(quota, exception: false)
          period = Float(period, exception: false)
          quota / period if quota && period&.positive?
        end

        def cgroup_integer(name)
          Integer(read_file(File.join(@cgroup_root, name)).to_s, exception: false)
        end

        def read_file(path)
          File.read(path).strip
        rescue SystemCallError
          nil
        end
      end
    end
  end
end
