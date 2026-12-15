# frozen_string_literal: true

module OrmBench
  # Pure statistics over latency samples (seconds) and per-round values. No IO, so it is tested on its own.
  module Stats
    MILLISECONDS = 1000.0
    OUTLIER_FENCE = 1.5
    PERCENTILES = { p50: 0.50, p95: 0.95, p99: 0.99, p999: 0.999 }.freeze

    module_function

    # Nearest-rank percentile on an already sorted array.
    def percentile(sorted, fraction)
      return nil if sorted.empty?

      sorted[((fraction * sorted.size).ceil - 1).clamp(0, sorted.size - 1)]
    end

    # Latency summary in milliseconds. Outliers are the samples above Q3 + 1.5 IQR (Tukey's fence).
    def latency(samples)
      return { count: 0 } if samples.empty?

      sorted = samples.sort
      summary = { count: sorted.size, mean: to_ms(sorted.sum / sorted.size), min: to_ms(sorted.first),
                  max: to_ms(sorted.last) }
      PERCENTILES.each { |name, fraction| summary[name] = to_ms(percentile(sorted, fraction)) }
      summary.merge(outliers: outliers(sorted))
    end

    def outliers(sorted)
      q1 = percentile(sorted, 0.25)
      q3 = percentile(sorted, 0.75)
      fence = q3 + (OUTLIER_FENCE * (q3 - q1))
      sorted.size - sorted.bsearch_index { it > fence }.then { it || sorted.size }
    end

    # Spread of independent rounds: the median is the reported value, the coefficient of variation says how noisy.
    def rounds(values)
      return { median: nil } if values.empty?

      sorted = values.sort
      mean = sorted.sum / sorted.size
      deviation = Math.sqrt(sorted.sum { (it - mean)**2 } / sorted.size)
      { median: round(percentile(sorted, 0.5)), min: round(sorted.first), max: round(sorted.last),
        cv_percent: mean.zero? ? 0.0 : round(deviation / mean * 100), values: sorted.map { round(it) } }
    end

    # Operations each worker completed: a pool that hands connections unfairly starves some workers.
    def spread(counts)
      sorted = counts.sort
      { min: sorted.first, median: percentile(sorted, 0.5), max: sorted.last }
    end

    # Two measurements differ only when their round ranges do not overlap.
    def overlap?(left, right)
      return false if left[:min].nil? || right[:min].nil?

      left[:min] <= right[:max] && right[:min] <= left[:max]
    end

    # Least-squares slope of y over x: memory growth per minute in the sustained profile.
    def slope(points)
      return 0.0 if points.size < 2

      mean_x = points.sum(&:first) / points.size.to_f
      mean_y = points.sum(&:last) / points.size.to_f
      spread = points.sum { |x, _| (x - mean_x)**2 }
      spread.zero? ? 0.0 : points.sum { |x, y| (x - mean_x) * (y - mean_y) } / spread
    end

    def to_ms(seconds) = round(seconds * MILLISECONDS, 4)
    def round(value, digits = 2) = value.round(digits)
  end
end
