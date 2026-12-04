# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      # The sums of one route in one minute of the stream series. Both stores add the batches into it, and the
      # queries add the stored points of a route, so the shape is the one BatchSchema::Streams gives per route.
      module StreamPoint
        module_function

        def empty
          { "rejected" => zeros(BatchSchema::STREAM_REJECTIONS), "closed" => zeros(BatchSchema::STREAM_CLOSINGS),
            "duration" => { "count" => 0, "sum" => 0.0, "buckets" => Array.new(BatchSchema::BUCKET_COUNT, 0) } }
            .merge(zeros(BatchSchema::STREAM_COUNTERS))
        end

        # entry is a route of a batch or a stored point; both have the same keys.
        def add(point, entry)
          BatchSchema::STREAM_COUNTERS.to_h { |key| [key, point[key] + entry[key]] }.merge(
            "rejected" => sum_hash(point["rejected"], entry["rejected"]),
            "closed" => sum_hash(point["closed"], entry["closed"]),
            "duration" => sum_duration(point["duration"], entry["duration"])
          )
        end

        def total(points)
          points.reduce(empty) { |sum, point| add(sum, point) }
        end

        def zeros(keys)
          keys.to_h { |key| [key, 0] }
        end

        def sum_hash(total, part)
          total.to_h { |key, value| [key, value + part[key]] }
        end

        def sum_duration(total, part)
          { "count" => total["count"] + part["count"], "sum" => total["sum"] + part["sum"],
            "buckets" => total["buckets"].zip(part["buckets"]).map { |old, new| old + new } }
        end
      end
    end
  end
end
