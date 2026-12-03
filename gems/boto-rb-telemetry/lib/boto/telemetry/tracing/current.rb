# frozen_string_literal: true

module Boto
  module Telemetry
    module Tracing
      # The trace of the request running in the current fiber. Fiber storage is copied into the fibers that
      # `concurrently` starts, so their SQL and operation spans land in the trace of the request.
      module Current
        KEY = :boto_telemetry_trace
        CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

        module_function

        def trace = Fiber[KEY]

        # Sets the trace of the running request and returns the one it replaces, so the caller can restore it.
        def set(trace)
          previous = Fiber[KEY]
          Fiber[KEY] = trace
          previous
        end
      end
    end
  end
end
