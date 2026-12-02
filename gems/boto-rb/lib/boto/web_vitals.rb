# frozen_string_literal: true

module Boto
  # Bucket bounds of the web vitals, shared by the :telemetry agent (which fills the buckets) and the gateway (which
  # estimates the p75 from them). Each list holds the official limits, so a rating never falls inside a bucket.
  module WebVitals
    CLS = "CLS"
    # Seconds, for LCP, INP, FCP and TTFB.
    TIMING_BOUNDS = [0.1, 0.2, 0.3, 0.5, 0.8, 1.0, 1.5, 1.8, 2.5, 3.0, 4.0, 5.0, 7.5, 10].freeze
    # The CLS score as it is: fine steps around its limits (0.1 and 0.25).
    CLS_BOUNDS = [0.01, 0.025, 0.05, 0.075, 0.1, 0.125, 0.15, 0.175, 0.2, 0.25, 0.3, 0.4, 0.5, 1.0].freeze

    module_function

    def bounds(metric) = metric == CLS ? CLS_BOUNDS : TIMING_BOUNDS
  end
end
