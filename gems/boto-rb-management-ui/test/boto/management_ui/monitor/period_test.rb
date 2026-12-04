# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    module Monitor
      class PeriodTest < Minitest::Test
        NOW = Time.utc(2026, 12, 1, 14, 0, 10)

        def test_only_the_known_names_are_valid
          assert_equal 3600, Period.parse("1h").seconds
          assert_raises(ArgumentError) { Period.parse("2h") }
          assert_raises(ArgumentError) { Period.parse(nil) }
        end

        def test_each_period_picks_a_step_that_keeps_the_chart_within_limits
          assert_equal 60, Period.parse("15m").step
          assert_equal 60, Period.parse("1h").step
          assert_equal 300, Period.parse("24h").step
          assert_equal 3_600, Period.parse("7d").step
        end

        def test_window_ends_at_the_end_of_the_current_minute
          from, to = Period.parse("1h").window(NOW)

          assert_equal Time.utc(2026, 12, 1, 14, 1, 0), to
          assert_equal Time.utc(2026, 12, 1, 13, 1, 0), from
        end
      end
    end
  end
end
