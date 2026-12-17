# frozen_string_literal: true

require "test_helper"

module Boto
  class Model
    class LocalTimeTest < Minitest::Test
      SAO_PAULO = "America/Sao_Paulo"
      SAO_PAULO_OFFSET = -10_800

      class Appointment < Boto::Model
        field :starts_at, Boto::LocalTime
      end

      def setup
        @application = TimeZone.application
        TimeZone.application = TimeZone.find(TimeZone::DEFAULT_APPLICATION)
      end

      def teardown
        TimeZone.application = @application
      end

      def test_stores_a_time_in_the_zone_in_use
        TimeZone.use(SAO_PAULO) do
          appointment = Appointment.new(starts_at: Time.utc(2026, 12, 12, 13))

          assert_equal SAO_PAULO_OFFSET, appointment.starts_at.utc_offset
          assert_equal 10, appointment.starts_at.hour
        end
      end

      class Visit < Boto::Model
        field :ends_at, Boto::LocalTime, required: false
      end

      def test_keeps_nil_in_an_optional_field
        assert_nil Visit.new(ends_at: nil).ends_at
      end

      def test_refuses_a_string
        error = assert_raises(Model::Invalid) { Appointment.new(starts_at: "2026-12-12T10:00") }

        assert_equal [{ field: :starts_at, message: "must be a Time" }], error.errors
      end
    end
  end
end
