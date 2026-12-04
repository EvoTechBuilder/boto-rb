# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # One browser series of a batch: a route and a metric, checked against the limits of the format.
        module PageEntry
          extend Checks

          def self.call(item)
            data = stringify(item, "page").slice(*PAGE_KEYS)
            data.merge(
              "route" => text(data["route"], "page route", max: MAX_PATH_LENGTH),
              "metric" => one_of(data["metric"], "page metric", PAGE_METRICS),
              "count" => count(data["count"], "page count"),
              "sum" => number(data["sum"], "page sum"),
              "buckets" => Series.buckets(data["buckets"], "page")
            )
          end
        end
      end
    end
  end
end
