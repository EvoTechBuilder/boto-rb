# frozen_string_literal: true

require "etc"
require "rbconfig"

module OrmBench
  # Where the numbers came from: Ruby, OS, CPU, memory, PostgreSQL and every gem version that shapes them.
  module Environment
    GEMS = %w[boto-rb boto-rb-data sequel sequel_pg activerecord pg async].freeze

    module_function

    def collect(database)
      { ruby: RUBY_DESCRIPTION, yjit_env: ENV.fetch("RUBY_YJIT_ENABLE", nil), os: command("uname -srm"),
        cpu: cpu, cores: Etc.nprocessors, memory_bytes: memory_bytes, postgres: database.server_info,
        gems: GEMS.to_h { [it, Gem.loaded_specs[it]&.version&.to_s] } }
    end

    def cpu
      return command("sysctl -n machdep.cpu.brand_string") if RUBY_PLATFORM.include?("darwin")

      # ARM Linux has no "model name" line in /proc/cpuinfo; lscpu names it, and the arch is the last resort.
      line = File.foreach("/proc/cpuinfo").find { it.start_with?("model name") }
      return line.split(":", 2).last.strip if line

      model = command("lscpu").lines.find { it.start_with?("Model name:") }
      model ? model.split(":", 2).last.strip : RbConfig::CONFIG["host_cpu"]
    end

    def memory_bytes
      return command("sysctl -n hw.memsize").to_i if RUBY_PLATFORM.include?("darwin")

      File.foreach("/proc/meminfo").find { it.start_with?("MemTotal:") }.split[1].to_i * Probe::KILOBYTE
    end

    # A missing tool (lscpu in a slim image) reads as empty.
    def command(line)
      IO.popen(line.split, err: File::NULL, &:read).strip
    rescue SystemCallError
      ""
    end
  end
end
