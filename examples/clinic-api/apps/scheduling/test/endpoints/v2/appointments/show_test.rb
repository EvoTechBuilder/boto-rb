# frozen_string_literal: true

require "test_helper"

class Scheduling::V2::Appointments::ShowTest < Minitest::Test
  def test_get_an_appointment
    appointment = new_appointment(new_doctor, starts_at: Time.utc(2030, 1, 1, 10))

    response = http(:get, "/v2/appointments/#{appointment.id}")

    assert_equal 200, response.status
    assert_equal "Ana", json(response)["patient_name"]
  end

  def test_a_missing_appointment_is_404
    assert_equal 404, http(:get, "/v2/appointments/999999").status
  end
end
