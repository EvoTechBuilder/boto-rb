# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # Sums route rows into points. Rows with the same minute and labels are summed here, never read as one:
        # with several gateway replicas on Postgres there can be more than one row per service, minute and labels.
        module Points
          SERVER_ERROR = 500
          SECONDS_PER_MINUTE = 60
          SPARK_MINUTES = 15
          QUANTILES = { "p50" => 0.5, "p95" => 0.95, "p99" => 0.99 }.freeze

          module_function

          def empty
            { "count" => 0, "errors" => 0, "sum" => 0.0, "buckets" => Array.new(BatchSchema::BUCKET_COUNT, 0) }
          end

          def total(rows)
            rows.each_with_object(empty) { |row, point| add(point, row) }
          end

          def group(rows)
            rows.each_with_object({}) { |row, groups| add(groups[yield(row)] ||= empty, row) }
          end

          def add(point, row)
            point["count"] += row["count"]
            point["sum"] += row["sum"]
            point["errors"] += row["count"] if row["status"].to_i >= SERVER_ERROR
            point["buckets"] = point["buckets"].zip(row["buckets"]).map { |sum, bucket| sum + bucket }
            point
          end

          def summary(point, seconds)
            count = point["count"]
            {
              "requests" => count, "requests_per_second" => count / seconds.to_f,
              "error_rate" => count.zero? ? nil : point["errors"] / count.to_f, "latency" => latency(point)
            }
          end

          def latency(point)
            QUANTILES.to_h { |name, quantile| [name, Percentile.from_buckets(point["buckets"], quantile)] }
          end

          # Requests per minute over the last SPARK_MINUTES minutes, the current one included.
          def spark(rows, now)
            per_minute = group(rows) { |row| row["minute"].to_i }
            last = Period.minute_floor(now)
            Array.new(SPARK_MINUTES) do |index|
              per_minute.fetch(last - ((SPARK_MINUTES - 1 - index) * SECONDS_PER_MINUTE), empty)["count"]
            end
          end
        end
      end
    end
  end
end
