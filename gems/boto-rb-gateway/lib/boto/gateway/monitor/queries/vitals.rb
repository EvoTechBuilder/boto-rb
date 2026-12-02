# frozen_string_literal: true

module Boto
  module Gateway
    module Monitor
      class Queries
        # The web vitals of a page: the p75 of each one from its buckets, in the panel's unit (ms, and CLS as a
        # plain number), and its rating by the official limits. The buckets hold seconds for the timings and the
        # CLS score as it is.
        module Vitals
          METRICS = %w[LCP INP CLS FCP TTFB].freeze
          # Good up to the first limit, needs improvement up to the second, poor above it.
          LIMITS = {
            "LCP" => [2500, 4000], "INP" => [200, 500], "CLS" => [0.1, 0.25], "FCP" => [1800, 3000],
            "TTFB" => [800, 1800]
          }.freeze
          # Bounds of the timings' buckets: they hold every limit above. Same list as
          # Boto::Telemetry::Browser::Collector::VITAL_BOUNDS (the gateway does not load the agent gem).
          VITAL_BOUNDS = [0.1, 0.2, 0.3, 0.5, 0.8, 1.0, 1.5, 1.8, 2.5, 3.0, 4.0, 5.0, 7.5, 10].freeze
          P75 = 0.75
          MS_PER_SECOND = 1000

          module_function

          # Hash with "p75" and "rating", both nil when the point has no data.
          def entry(metric, point)
            value = value(metric, Percentile.from_buckets(point["buckets"], P75, bounds: bounds(metric)))
            { "p75" => value, "rating" => rating(metric, value) }
          end

          def bounds(metric)
            metric == "CLS" ? Percentile::BOUNDS : VITAL_BOUNDS
          end

          def value(metric, estimate)
            return if estimate.nil?

            metric == "CLS" ? estimate : estimate * MS_PER_SECOND
          end

          def rating(metric, value)
            return if value.nil?

            good, poor = LIMITS.fetch(metric)
            return "good" if value <= good
            return "needs_improvement" if value <= poor

            "poor"
          end
        end
      end
    end
  end
end
