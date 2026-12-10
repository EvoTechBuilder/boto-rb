# frozen_string_literal: true

require "test_helper"

class Scheduling::V1::AppointmentInputSchemaTest < Minitest::Test
  def valid_input(time: "09:30")
    { "doctor_id" => 1, "patient_name" => "Ana", "date" => "2030-01-01", "time" => time }
  end

  def test_coerces_a_valid_input
    input = Scheduling::V1::AppointmentInputSchema.coerce(valid_input)

    assert_equal "09:30", input.time
  end

  def test_rejects_a_time_that_is_not_hh_mm
    assert_raises(Boto::Types::Invalid) { Scheduling::V1::AppointmentInputSchema.coerce(valid_input(time: "25:00")) }
  end
end
