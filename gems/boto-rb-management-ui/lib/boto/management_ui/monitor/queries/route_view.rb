# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # The route list of a service: one entry per verb and route, with its points, its spark and whether it has
        # an N+1 group and whether it has SSE streams in the period. Routes without a match (nil) go last.
        class RouteView
          SECONDS_PER_MINUTE = 60

          def self.key(row)
            row["route"].nil? ? [nil, nil] : [row["verb"], row["route"]]
          end

          # streamed: the route strings with streams in the period.
          def initialize(period:, now:, flagged:, streamed: [])
            @period = period
            @now = now
            @flagged = flagged
            @streamed = streamed
          end

          def call(rows)
            entries = rows.group_by { |row| self.class.key(row) }.map do |key, group|
              entry(key, group).merge("n_plus_one" => @flagged.include?(key), "streams" => @streamed.include?(key.last))
            end
            entries.sort_by { |entry| [entry["route"].nil? ? 1 : 0, -entry["requests"]] }
          end

          private

          def entry(key, rows)
            verb, route = key
            point = Points.total(rows)
            Points.summary(point, @period.seconds).merge(
              "verb" => verb, "route" => route,
              "requests_per_minute" => point["count"] * SECONDS_PER_MINUTE / @period.seconds.to_f,
              "spark" => Points.spark(rows, @now)
            )
          end
        end
      end
    end
  end
end
