# frozen_string_literal: true

module Boto
  module Telemetry
    # One timed step inside a trace. `start` is relative to the start of the trace, in seconds.
    Span = Data.define(:kind, :name, :start, :duration)
  end
end
