# frozen_string_literal: true

module Boto
  module Telemetry
    # The aggregation the metrics reader builds for histograms.
    # - Histograms use the OpenTelemetry HTTP buckets, in seconds. The SDK ignores the instrument advice, and a
    #   view costs allocations on every record (it merges and checks the attributes each time), so the
    #   boundaries go in the reader's default histogram aggregation instead.
    # - It updates an existing series directly: the SDK's update hashes the attributes again for the exemplar
    #   storage even when exemplars are off, and it runs on every request. The first record of a series (and
    #   any exemplar) still goes through the SDK.
    # shortcut: depends on the HistogramDataPoint fields of opentelemetry-metrics-sdk 0.22 (the gemspec pins
    # ~> 0.22.0); recheck SecondsHistogram#update when upgrading it.
    module Aggregations
      BOUNDARIES = [0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1, 2.5, 5, 7.5, 10].freeze
      HISTOGRAM_KIND = :histogram

      # The SDK builds it from the reader preference with only exemplar_reservoir:, so the boundaries are fixed here.
      class SecondsHistogram < OpenTelemetry::SDK::Metrics::Aggregation::ExplicitBucketHistogram
        def initialize(**options)
          super(boundaries: BOUNDARIES, **options)
        end

        def update(amount, attributes, data_points, cardinality_limit, exemplar_offer: false)
          point = data_points[attributes] unless exemplar_offer
          return super unless point

          record(point, amount)
          nil
        end

        private

        def record(point, amount)
          if @record_min_max
            point.max = amount if amount > point.max
            point.min = amount if amount < point.min
          end
          point.sum += amount
          point.count += 1
          point.bucket_counts[@boundaries.bsearch_index { |bound| bound >= amount } || @boundaries.size] += 1
        end
      end

      module_function

      # Must run before the instruments are created: each one takes its aggregation from the reader when it registers.
      def prefer(reader)
        preferences = reader.default_aggregation if reader.respond_to?(:default_aggregation)
        return reader unless preferences.is_a?(Hash) && !preferences.frozen?

        preferences[HISTOGRAM_KIND] = SecondsHistogram
        reader
      end
    end
  end
end
