# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # The "children" of a trace: the traces of other services that its http spans called. Each child carries its
        # own children, and the walk stops at MAX_DEPTH levels, so a call loop (A -> B -> A) ends.
        class TraceTree
          MAX_DEPTH = 5
          # A browser trace calls through its fetch spans; a service trace through its http spans.
          CALL_KINDS = %w[http fetch].freeze

          def initialize(store:)
            @store = store
          end

          def call(trace)
            trace.merge("children" => children(trace, 1))
          end

          private

          # depth is the level of the traces returned: the children of the root are level 1.
          def children(trace, depth)
            return [] if depth > MAX_DEPTH

            callees(trace).map { |child| child.merge("children" => children(child, depth + 1)) }
          end

          def callees(trace)
            ids = http_span_ids(trace)
            return [] if ids.empty?

            @store.traces_by_id(trace["trace_id"]).select do |other|
              other["service"] != trace["service"] && ids.include?(other["parent_id"])
            end
          end

          def http_span_ids(trace)
            trace["spans"].filter_map { |span| span["id"] if CALL_KINDS.include?(span["kind"]) }
          end
        end
      end
    end
  end
end
