# frozen_string_literal: true

require "test_helper"

module Boto
  class LocalTimeTest < Minitest::Test
    SAO_PAULO = "America/Sao_Paulo"
    SAO_PAULO_OFFSET = -10_800
    DST_OFFSET = -7_200
    WALL_CLOCK = "%Y-%m-%d %H:%M %z"
    INVALID_MESSAGE = "must be a valid time in America/Sao_Paulo"
    STATIC_MESSAGE = "must be a date-time (ISO 8601)"

    def setup
      @application = TimeZone.application
      TimeZone.application = TimeZone.find(TimeZone::DEFAULT_APPLICATION)
    end

    def teardown
      TimeZone.application = @application
    end

    def coerce(value)
      Types.build(LocalTime).coerce(value)
    end

    def coerce_error(value)
      error = assert_raises(Types::Invalid) { coerce(value) }
      error.errors.map { |item| item[:message] }
    end

    def wall_clock(time) = time.strftime(WALL_CLOCK)

    def test_zoned_strings_keep_their_instant_in_the_zone_in_use
      TimeZone.use(SAO_PAULO) do
        assert_equal "2026-12-12 10:00 -0300", wall_clock(coerce("2026-12-12T13:00Z"))
        assert_equal "2026-12-12 10:00 -0300", wall_clock(coerce("2026-12-12T10:00-03:00"))
        assert_equal "2026-12-12 10:00 -0300", wall_clock(coerce("2026-12-12T10:00:00.000-03:00"))
      end
    end

    def test_string_without_offset_is_wall_clock_in_the_zone_in_use
      TimeZone.use(SAO_PAULO) do
        assert_equal "2026-12-12 10:00 -0300", wall_clock(coerce("2026-12-12T10:00"))
        assert_equal "2026-12-12 10:00 -0300", wall_clock(coerce("2026-12-12T10:00:00"))
      end
    end

    def test_string_without_offset_reads_the_repeated_hour_as_its_first_occurrence
      TimeZone.use(SAO_PAULO) do
        assert_equal DST_OFFSET, coerce("2019-02-16T23:30").utc_offset
      end
    end

    def test_string_without_offset_in_a_skipped_hour_is_a_422_message
      TimeZone.use(SAO_PAULO) do
        assert_equal [INVALID_MESSAGE], coerce_error("2018-11-04T00:30")
      end
    end

    def test_without_a_use_the_application_zone_applies
      assert_equal "2026-12-12 10:00 +0000", wall_clock(coerce("2026-12-12T10:00"))
      assert_equal "2026-12-12 13:00 +0000", wall_clock(coerce("2026-12-12T13:00Z"))
    end

    def test_time_is_moved_to_the_zone_in_use
      time = Time.utc(2026, 12, 12, 13)
      TimeZone.use(SAO_PAULO) do
        assert_equal "2026-12-12 10:00 -0300", wall_clock(coerce(time))
        assert_equal SAO_PAULO_OFFSET, coerce(time).utc_offset
      end
    end

    def test_invalid_values_get_the_static_message
      assert_equal [STATIC_MESSAGE], coerce_error("ontem")
      assert_equal [STATIC_MESSAGE], coerce_error("2026-12-12")
      assert_equal [STATIC_MESSAGE], coerce_error(42)
      assert_equal [STATIC_MESSAGE], coerce_error("2026-02-30T10:00")
    end

    def test_dump_writes_the_offset_of_the_zone_in_use
      type = Types.build(LocalTime)
      time = Time.utc(2026, 12, 12, 13)
      TimeZone.use(SAO_PAULO) do
        assert_equal "2026-12-12T10:00:00.000-03:00", type.dump(time)
      end
      assert_equal "2026-12-12T13:00:00.000Z", type.dump(time)
    end

    def test_json_schema_carries_the_application_zone_name
      TimeZone.application = TimeZone.find(SAO_PAULO)
      schema = Types.build(LocalTime).json_schema

      assert_equal({ "type" => "string", "format" => "date-time", "x-boto-time-zone" => SAO_PAULO }, schema)
    end

    def test_schema_property_carries_the_zone_for_openapi
      TimeZone.application = TimeZone.find(SAO_PAULO)
      schema = Class.new(Boto::Schema) { field :starts_at, Boto::LocalTime }
      property = schema.json_schema.fetch("properties").fetch("starts_at")

      assert_equal SAO_PAULO, property["x-boto-time-zone"]
      assert_equal "date-time", property["format"]
    end

    def test_time_stays_strict_and_rejects_a_string_without_offset
      error = assert_raises(Types::Invalid) { Types.build(Time).coerce("2026-12-12T10:00") }
      assert_equal "must be a date-time (ISO 8601 with time zone)", error.errors.first[:message]
    end

    def test_invalid_local_time_is_unprocessable_in_params
      params = Params.new.declare(:starts_at, LocalTime)
      error = TimeZone.use(SAO_PAULO) do
        assert_raises(Boto::Error::Unprocessable) do
          params.call(path: {}, query: {}, body: { "starts_at" => "2018-11-04T00:30" })
        end
      end

      assert_equal 422, error.status
      assert_equal [{ param: "starts_at", message: INVALID_MESSAGE }], error.errors
    end

    # The offset form costs no more than Time's own coercion plus the move to the zone's offset, whose objects Ruby
    # allocates itself and change between Ruby versions.
    def test_coercion_allocates_only_the_zone_conversion_over_time
      time_type = Types.build(Time)
      local_type = Types.build(LocalTime)
      input = "2026-12-12T13:00:00Z"
      parsed = time_type.coerce(input)
      TimeZone.use(SAO_PAULO) do
        3.times { time_type.coerce(input) && local_type.coerce(input) && parsed.getlocal(SAO_PAULO_OFFSET) }
        conversion = allocations { parsed.getlocal(SAO_PAULO_OFFSET) }
        ceiling = allocations { time_type.coerce(input) } + conversion

        assert_operator allocations { local_type.coerce(input) }, :<=, ceiling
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
