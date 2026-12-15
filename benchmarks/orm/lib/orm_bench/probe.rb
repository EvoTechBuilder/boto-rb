# frozen_string_literal: true

require "objspace"

module OrmBench
  # Process-level readings: GC counters, allocated objects and bytes, resident memory. All native to Ruby or the OS.
  module Probe
    KILOBYTE = 1024
    GC_KEYS = %i[count minor_gc_count major_gc_count time total_allocated_objects heap_live_slots
                 old_objects].freeze

    module_function

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    def gc_snapshot = GC.stat.slice(*GC_KEYS)

    # GC.stat(:time) is in milliseconds (Ruby >= 3.1).
    def gc_delta(before, after = gc_snapshot)
      { count: after[:count] - before[:count], minor: after[:minor_gc_count] - before[:minor_gc_count],
        major: after[:major_gc_count] - before[:major_gc_count], time_ms: after[:time] - before[:time],
        allocated_objects: after[:total_allocated_objects] - before[:total_allocated_objects] }
    end

    # Bytes of the objects the block allocated, by ObjectSpace.memsize_of. The GC is off only during this pass, so
    # nothing it allocated is collected before it is counted; the timing passes always run with the GC on.
    def allocated_bytes
      GC.start
      GC.disable
      ObjectSpace.trace_object_allocations_start
      yield
      ObjectSpace.trace_object_allocations_stop
      count_traced
    ensure
      ObjectSpace.trace_object_allocations_clear
      GC.enable
    end

    def count_traced
      objects = 0
      bytes = 0
      ObjectSpace.each_object do |object|
        next if ObjectSpace.allocation_sourcefile(object).nil?

        objects += 1
        bytes += ObjectSpace.memsize_of(object)
      end
      { objects: objects, bytes: bytes }
    end

    # Resident set size in KiB: /proc on Linux, ps elsewhere (macOS). Read only between measured windows.
    def rss_kb
      status = "/proc/self/status"
      return File.foreach(status).find { it.start_with?("VmRSS:") }.split[1].to_i if File.exist?(status)

      `ps -o rss= -p #{Process.pid}`.to_i
    end
  end
end
