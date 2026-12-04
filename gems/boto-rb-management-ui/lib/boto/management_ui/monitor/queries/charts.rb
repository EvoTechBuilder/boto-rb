# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # Chart points: the minutes of a period grouped into buckets of `step` seconds, aligned to the epoch.
        # Requests are per second over the bucket; CPU and memory are the average of its minutes.
        class Charts
          def initialize(step:, from:, to:)
            @step = step
            @from = from.to_i
            @to = to.to_i
          end

          def build(route_rows, runtime_rows)
            points = Points.group(route_rows) { |row| bucket_of(row["minute"]) }
            runtime = runtime_rows.group_by { |row| bucket_of(row["minute"]) }
            starts = bucket_starts
            {
              "step" => @step,
              "requests" => starts.map { |start| requests_point(start, points.fetch(start, Points.empty)) },
              "latency" => starts.map { |start| latency_point(start, points.fetch(start, Points.empty)) },
              "cpu" => starts.map { |start| usage_point(start, runtime.fetch(start, []), "cores", "cpu_limit") },
              "memory" => starts.map { |start| usage_point(start, runtime.fetch(start, []), "memory", "memory_limit") }
            }
          end

          def bucket_starts
            (bucket_of(@from)...@to).step(@step).to_a
          end

          def bucket_of(time)
            seconds = time.to_i
            seconds - (seconds % @step)
          end

          private

          def requests_point(start, point)
            { "at" => at(start), "per_second" => point["count"] / @step.to_f,
              "errors_per_second" => point["errors"] / @step.to_f }
          end

          def latency_point(start, point)
            { "at" => at(start) }.merge(Points.latency(point))
          end

          def usage_point(start, rows, usage_key, limit_key)
            minutes = RuntimeView.minute_totals(rows)
            { "at" => at(start), "usage" => average(minutes, usage_key), "limit" => average(minutes, limit_key) }
          end

          def average(minutes, key)
            values = minutes.filter_map { |totals| totals[key] }
            values.empty? ? nil : values.sum / values.size.to_f
          end

          def at(start)
            Queries.iso(Time.at(start))
          end
        end
      end
    end
  end
end
