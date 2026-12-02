# frozen_string_literal: true

module Boto
  module Gateway
    module Monitor
      class Queries
        # The web vitals of a page: the p75 of each one from its buckets, in the panel's unit (ms, and CLS as a
        # plain number), and its rating by the official limits. The buckets hold seconds for the timings and CLS
        # multiplied by CLS_SCALE.
        module Vitals
          METRICS = %w[LCP INP CLS FCP TTFB].freeze
          # Good up to the first limit, needs improvement up to the second, poor above it.
          LIMITS = {
            "LCP" => [2500, 4000], "INP" => [200, 500], "CLS" => [0.1, 0.25], "FCP" => [1800, 3000],
            "TTFB" => [800, 1800]
          }.freeze
          P75 = 0.75
          MS_PER_SECOND = 1000
          CLS_SCALE = 1000.0

          module_function

          # Hash with "p75" and "rating", both nil when the point has no data.
          def entry(metric, point)
            value = value(metric, Percentile.from_buckets(point["buckets"], P75))
            { "p75" => value, "rating" => rating(metric, value) }
          end

          def value(metric, estimate)
            return if estimate.nil?

            metric == "CLS" ? estimate / CLS_SCALE : estimate * MS_PER_SECOND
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
