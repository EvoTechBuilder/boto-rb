# frozen_string_literal: true

module Boto
  module Telemetry
    module Tracing
      # One timed step inside a trace. `start` is relative to the start of the trace, in seconds. `id` is only set on
      # the spans whose id goes out to another service (the outgoing HTTP calls), where it is the parent of its trace.
      Span = Data.define(:kind, :name, :start, :duration, :id) do
        def initialize(id: nil, **rest) = super(id:, **rest)

        def to_h
          hash = super
          id ? hash : hash.except(:id)
        end
      end
    end
  end
end
