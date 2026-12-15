# frozen_string_literal: true

require "minitest/autorun"
require_relative "../../lib/orm_bench/stats"

class StatsTest < Minitest::Test
  def test_percentile_uses_nearest_rank
    sorted = (1..100).to_a

    assert_equal 50, OrmBench::Stats.percentile(sorted, 0.50)
    assert_equal 95, OrmBench::Stats.percentile(sorted, 0.95)
    assert_equal 99, OrmBench::Stats.percentile(sorted, 0.99)
    assert_equal 7, OrmBench::Stats.percentile([7], 0.99)
  end

  def test_latency_reports_milliseconds_and_outliers
    samples = Array.new(99, 0.001) + [0.5]
    summary = OrmBench::Stats.latency(samples)

    assert_equal 100, summary[:count]
    assert_in_delta 1.0, summary[:p50]
    assert_in_delta 1.0, summary[:p99]
    assert_in_delta 500.0, summary[:max]
    assert_equal 1, summary[:outliers]
  end

  def test_rounds_reports_median_and_variation
    summary = OrmBench::Stats.rounds([100.0, 110.0, 90.0])

    assert_in_delta 100.0, summary[:median]
    assert_in_delta 8.16, summary[:cv_percent]
    assert_equal [90.0, 100.0, 110.0], summary[:values]
  end

  def test_slope_fits_a_line
    assert_in_delta 2.0, OrmBench::Stats.slope([[0, 1], [1, 3], [2, 5]])
    assert_in_delta 0.0, OrmBench::Stats.slope([[0, 1]])
  end

  def test_spread_reports_min_median_max
    assert_equal({ min: 1, median: 5, max: 9 }, OrmBench::Stats.spread([9, 1, 5]))
  end

  def test_overlap_compares_round_ranges
    assert OrmBench::Stats.overlap?({ min: 1, max: 5 }, { min: 4, max: 9 })
    refute OrmBench::Stats.overlap?({ min: 1, max: 3 }, { min: 4, max: 9 })
  end
end
