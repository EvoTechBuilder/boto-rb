# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # Stream points by service, minute and route. A batch adds into the point of its key, so the instances of a
        # service sum up, as the SQL store does.
        class StreamTable
          def initialize
            @points = {}
          end

          def add(service, minute, streams)
            streams["routes"].each do |entry|
              key = [service, minute, entry["route"]]
              @points[key] = StreamPoint.add(@points.fetch(key) { StreamPoint.empty }, entry)
            end
          end

          def rows(service:, from:, to:)
            @points.filter_map do |(name, minute, route), point|
              next unless name == service && minute >= from.to_i && minute < to.to_i

              { "minute" => Time.at(minute).utc, "route" => route }.merge(point)
            end.sort_by { |row| row["minute"] }
          end

          def prune(cutoff)
            @points.delete_if { |(_name, minute, _route), _point| minute < cutoff.to_i }
          end
        end
      end
    end
  end
end
