# frozen_string_literal: true

require "test_helper"

module Boto
  class TimeZoneTest < Minitest::Test
    SAO_PAULO = "America/Sao_Paulo"
    SAO_PAULO_OFFSET = -10_800
    DST_OFFSET = -7_200
    NOON_LOCAL_HOUR = 10
    CLOCK_UTC_EVENING = -> { Time.utc(2026, 12, 12, 1, 0) }

    def setup
      @application = TimeZone.application
    end

    def teardown
      TimeZone.application = @application
    end

    def test_finds_a_zone_by_name
      assert_equal SAO_PAULO, TimeZone.find(SAO_PAULO).name
      assert_equal "UTC", TimeZone.find("UTC").name
    end

    def test_find_returns_the_same_frozen_instance
      first = TimeZone.find(SAO_PAULO)

      assert_same first, TimeZone.find(SAO_PAULO)
      assert_predicate first, :frozen?
    end

    def test_find_does_not_allocate_on_a_cache_hit
      TimeZone.find(SAO_PAULO)
      50.times { TimeZone.find(SAO_PAULO) }

      # The first window pays for the harness; the steady state is the one asserted.
      windows = Array.new(2) do
        before = GC.stat(:total_allocated_objects)
        TimeZone.find(SAO_PAULO)
        GC.stat(:total_allocated_objects) - before
      end

      assert_equal 0, windows.last
    end

    def test_unknown_name_suggests_the_closest_identifier
      error = assert_raises(TimeZone::UnknownError) { TimeZone.find("America/Sao_Paul") }

      assert_equal 'unknown time zone "America/Sao_Paul"; did you mean "America/Sao_Paulo"?', error.message
      assert_kind_of ArgumentError, error
    end

    def test_unknown_name_without_suggestion_has_a_plain_message
      error = assert_raises(TimeZone::UnknownError) { TimeZone.find("Nowhere/At_All") }

      assert_equal 'unknown time zone "Nowhere/At_All"', error.message
    end

    def test_missing_zoneinfo_points_to_tzinfo_data
      source = Object.new
      def source.get(_name) = raise(TZInfo::DataSourceNotFound)

      error = assert_raises(TimeZone::MissingDataError) { TimeZone.send(:build, "Pacific/Chatham", source: source) }

      assert_includes error.message, 'gem "tzinfo-data"'
    end

    def test_now_uses_the_clock_in_the_zone
      now = TimeZone.find(SAO_PAULO).now(clock: CLOCK_UTC_EVENING)

      assert_equal 22, now.hour
      assert_equal SAO_PAULO_OFFSET, now.utc_offset
    end

    def test_today_is_the_date_in_the_zone_not_in_utc
      today = TimeZone.find(SAO_PAULO).today(clock: CLOCK_UTC_EVENING)

      assert_equal Date.new(2026, 12, 11), today
      assert_kind_of Date, today
    end

    def test_local_builds_a_plain_time_in_the_zone
      value = TimeZone.find(SAO_PAULO).local(2026, 12, 12, NOON_LOCAL_HOUR)

      assert_instance_of Time, value
      assert_equal SAO_PAULO_OFFSET, value.utc_offset
      assert_equal NOON_LOCAL_HOUR, value.hour
    end

    def test_local_in_a_gap_raises_invalid_time
      error = assert_raises(TimeZone::InvalidTime) do
        TimeZone.find(SAO_PAULO).local(2018, 11, 4, 0, 30)
      end

      assert_equal "must be a valid time in America/Sao_Paulo", error.message
      assert_kind_of ArgumentError, error
    end

    def test_local_in_a_repeated_hour_keeps_the_first_occurrence
      value = TimeZone.find(SAO_PAULO).local(2019, 2, 16, 23, 30)

      assert_equal DST_OFFSET, value.utc_offset
      assert_equal Time.utc(2019, 2, 17, 1, 30), value.utc
    end

    def test_at_keeps_the_instant
      instant = Time.utc(2026, 12, 12, 1, 0)
      value = TimeZone.find(SAO_PAULO).at(instant)

      assert_equal instant, value
      assert_equal SAO_PAULO_OFFSET, value.utc_offset
    end

    def test_utc_predicate
      assert_predicate TimeZone.find("UTC"), :utc?
      refute_predicate TimeZone.find(SAO_PAULO), :utc?
    end

    def test_to_s_and_inspect_show_the_name
      zone = TimeZone.find(SAO_PAULO)

      assert_equal SAO_PAULO, zone.to_s
      assert_equal "#<Boto::TimeZone America/Sao_Paulo>", zone.inspect
    end

    def test_application_defaults_to_utc
      TimeZone.application = nil

      assert_equal "UTC", TimeZone.application.name
    end

    def test_use_applies_the_zone_inside_the_block_only
      result = TimeZone.use(SAO_PAULO) do
        assert_equal SAO_PAULO, TimeZone.current.name
        :done
      end

      assert_equal :done, result
      assert_equal @application.name, TimeZone.current.name
    end

    def test_use_accepts_an_instance
      zone = TimeZone.find(SAO_PAULO)

      TimeZone.use(zone) { assert_same zone, TimeZone.current }
    end

    def test_use_restores_the_previous_zone_after_an_exception
      assert_raises(RuntimeError) do
        TimeZone.use(SAO_PAULO) { raise "boom" }
      end

      assert_equal @application.name, TimeZone.current.name
    end

    def test_use_restores_the_outer_zone_when_nested
      TimeZone.use(SAO_PAULO) do
        TimeZone.use("Europe/Lisbon") { assert_equal "Europe/Lisbon", TimeZone.current.name }

        assert_equal SAO_PAULO, TimeZone.current.name
      end
    end

    def test_use_does_not_leak_into_a_fiber_created_outside
      fiber = Fiber.new { TimeZone.current.name }

      assert_equal @application.name, fiber.resume
    end

    def test_fiber_created_before_use_keeps_the_application_zone
      fiber = Fiber.new { TimeZone.current.name }

      TimeZone.use(SAO_PAULO) { assert_equal @application.name, fiber.resume }
    end

    def test_fiber_created_inside_use_inherits_the_zone
      TimeZone.use(SAO_PAULO) do
        assert_equal SAO_PAULO, Fiber.new { TimeZone.current.name }.resume
      end
    end

    def test_use_with_an_unknown_name_leaves_the_current_zone_alone
      TimeZone.use(SAO_PAULO) do
        assert_raises(TimeZone::UnknownError) { TimeZone.use("Nowhere/At_All") { flunk } }

        assert_equal SAO_PAULO, TimeZone.current.name
      end
    end

    # The cached offset path must agree with TZInfo on every hour around the old Sao Paulo transitions.
    def test_local_agrees_with_tzinfo_across_daylight_saving_years
      zone = TimeZone.find(SAO_PAULO)
      tzinfo = zone.tzinfo
      start = Time.utc(2018, 1, 1)
      (0...(2 * 365 * 24)).each do |hour|
        clock = start + (hour * 3600)
        expected = begin
          tzinfo.local_to_utc(clock, true)
        rescue TZInfo::PeriodNotFound
          nil
        end
        assert_local_matches(zone, clock, expected)
      end
    end

    def test_at_and_local_allocate_one_time_away_from_a_transition
      zone = TimeZone.find(SAO_PAULO)
      time = Time.utc(2026, 12, 12, 13)
      zone.at(time)
      zone.local(2026, 12, 12, 10)

      assert_operator allocations { zone.at(time) }, :<=, 1
      assert_operator allocations { zone.local(2026, 12, 12, 10) }, :<=, 3
    end

    private

    def assert_local_matches(zone, clock, expected)
      args = [clock.year, clock.month, clock.day, clock.hour]
      if expected.nil?
        assert_raises(TimeZone::InvalidTime) { zone.local(*args) }
      else
        local = zone.local(*args)

        assert_equal expected, local, clock.inspect
        assert_equal zone.tzinfo.utc_to_local(expected).utc_offset, local.utc_offset
      end
    end

    # The first run of a measured line allocates a harness object, so the window is repeated and the last is kept.
    def allocations(&)
      Array.new(2) { window(&) }.last
    end

    def window
      before = GC.stat(:total_allocated_objects)
      yield
      GC.stat(:total_allocated_objects) - before
    end
  end
end
