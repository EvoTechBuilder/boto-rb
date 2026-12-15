# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # The SSE streams of a batch: the open gauge of the process and one entry per route, with its deltas.
        # Optional as a whole: an app without the stream observer sends no "streams" key, which is nil here.
        module Streams
          extend Checks

          def self.call(value)
            return nil if value.nil?

            data = stringify(value, "streams")
            { "open" => count(data["open"], "streams open"),
              "routes" => list(data["routes"], "streams routes", max: MAX_STREAM_ROUTES).map { |item| route(item) } }
          end

          def self.route(item)
            data = stringify(item, "streams route")
            { "route" => text(data["route"], "streams route", max: MAX_PATH_LENGTH) }
              .merge(counters(data), "rejected" => reasons(data["rejected"], "rejected", STREAM_REJECTIONS),
                                     "closed" => reasons(data["closed"], "closed", STREAM_CLOSINGS), "duration" => duration(data["duration"]))
          end

          def self.counters(data)
            STREAM_COUNTERS.to_h { |key| [key, count(data[key], "streams #{key}")] }
          end

          def self.reasons(value, name, keys)
            data = stringify(value, "streams #{name}")
            keys.to_h { |key| [key, count(data[key], "streams #{name} #{key}")] }
          end

          def self.duration(value)
            data = stringify(value, "streams duration")
            { "count" => count(data["count"], "streams duration count"),
              "sum" => number(data["sum"], "streams duration sum"),
              "buckets" => Series.buckets(data["buckets"], "streams duration") }
          end
        end
      end
    end
  end
end
