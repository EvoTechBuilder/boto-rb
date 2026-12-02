# frozen_string_literal: true

module Boto
  module Gateway
    module Monitor
      class Queries
        # The calls of a spa to the APIs of other services, by ref and operation: how many, the latency the browser
        # saw (seconds, as the route latencies), and the share that failed (status 0 or 5xx).
        class BrowserCalls
          NO_RESPONSE = 0

          def initialize(rows)
            @rows = rows
          end

          def call
            @rows.group_by { |row| [row["ref"], row["operation"]] }
                 .map { |(ref, operation), rows| entry(ref, operation, rows) }
                 .sort_by { |entry| [-entry["calls"], entry["ref"], entry["operation"]] }
          end

          private

          # shortcut: the routes series name no operationId, so the service p95 stays nil until the gateway can match
          # an operationId to a route (open question in the task 13 report).
          def entry(ref, operation, rows)
            point = Points.total(rows)
            { "ref" => ref, "operation" => operation, "calls" => point["count"],
              "error_rate" => error_rate(rows, point["count"]), "service_p95" => nil }
              .merge(Points.latency(point))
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
