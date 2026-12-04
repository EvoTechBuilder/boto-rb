# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # The SSE streams of a service by route: opened and resumed, the refusals and closings by reason, the events,
        # the failures, and the p50 and p95 of the stream duration. It is not the latency of the route, which ends
        # when the headers are sent (proposal 0044).
        class Streams
          QUANTILES = %w[p50 p95].freeze

          # rows: the per-minute stream rows of the period, as the store returns them.
          def initialize(rows)
            @rows = rows
          end

          def call
            @rows.group_by { |row| row["route"] }
                 .map { |route, rows| entry(route, StreamPoint.total(rows)) }
                 .sort_by { |entry| [-entry["opened"], entry["route"]] }
          end

          private

          def entry(route, point)
            duration = point["duration"]
            { "route" => route }.merge(point.except("duration"),
                                       "duration" => { "count" => duration["count"] }.merge(quantiles(duration)))
          end

          def quantiles(duration)
            Points.latency("buckets" => duration["buckets"]).slice(*QUANTILES)
          end
        end
      end
    end
  end
end
