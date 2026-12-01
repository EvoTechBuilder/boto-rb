# frozen_string_literal: true

module Boto
  module Telemetry
    # The duration histograms use the OpenTelemetry HTTP buckets. The SDK ignores the instrument advice,
    # so the boundaries go in a view, which must be registered before the instruments are created.
    module DurationBuckets
      BOUNDARIES = [0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1, 2.5, 5, 7.5, 10].freeze
      NAMES = [RequestMetrics::DURATION_NAME, OperationTracing::DURATION_NAME].freeze
      AGGREGATION = OpenTelemetry::SDK::Metrics::Aggregation::ExplicitBucketHistogram

      module_function

      def add_views(meter_provider)
        NAMES.each do |name|
          meter_provider.add_view(name, aggregation: AGGREGATION.new(boundaries: BOUNDARIES))
        end
      end
    end
  end
end
