# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # Traces by service, oldest first, capped to the newest max_traces.
        class TraceTable
          include Staleness

          def initialize(max_traces:)
            @max_traces = max_traces
            @traces = {}
          end

          def add(service, traces)
            @traces[service] = (@traces.fetch(service, []) + traces).last(@max_traces)
          end

          def recent(service, limit:)
            @traces.fetch(service, []).last(limit).reverse
          end

          def find(service, trace_id)
            @traces.fetch(service, []).find { |trace| trace["trace_id"] == trace_id }
          end

          def by_id(trace_id)
            @traces.flat_map do |service, traces|
              traces.select { |trace| trace["trace_id"] == trace_id }.map { |trace| trace.merge("service" => service) }
            end
          end

          def prune(cutoff)
            @traces.transform_values! { |traces| traces.reject { |trace| stale?(trace["started_at"], cutoff) } }
          end
        end
      end
    end
  end
end
