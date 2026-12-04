# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # The calls of a spa to the APIs of other services, by ref and operation: how many, the latency the browser
        # saw (seconds, as the route latencies), and the share that failed (status 0 or 5xx).
        class BrowserCalls
          NO_RESPONSE = 0
          HEAD = "HEAD"

          # routes_by_ref: the route series rows of each service, by ref, to find the service side of a call.
          def initialize(rows, routes_by_ref: {})
            @rows = rows
            @routes_by_ref = routes_by_ref
          end

          def call
            @rows.group_by { |row| [row["ref"], row["operation"]] }
                 .map { |(ref, operation), rows| entry(ref, operation, rows) }
                 .sort_by { |entry| [-entry["calls"], entry["ref"], entry["operation"]] }
          end

          private

          def entry(ref, operation, rows)
            point = Points.total(rows)
            { "ref" => ref, "operation" => operation, "calls" => point["count"],
              "error_rate" => error_rate(rows, point["count"]), "service_p95" => service_p95(ref, operation) }
              .merge(Points.latency(point))
          end

          # The p95 of the service's route series for the same operationId, summed over statuses; nil without data.
          # HEAD shares the operationId of its GET but the browser never sends it, so it stays out.
          def service_p95(ref, operation)
            return nil if operation.nil?

            rows = @routes_by_ref.fetch(ref, []).select { |row| row["operation"] == operation && row["verb"] != HEAD }
            Points.latency(Points.total(rows))["p95"]
          end

          def error_rate(rows, calls)
            return if calls.zero?

            rows.select { |row| failed?(row["status"].to_i) }.sum { |row| row["count"] } / calls.to_f
          end

          def failed?(status)
            status == NO_RESPONSE || status >= Points::SERVER_ERROR
          end
        end
      end
    end
  end
end
