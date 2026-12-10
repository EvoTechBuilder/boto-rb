# frozen_string_literal: true

require "test_helper"

class Scheduling::V2::Appointments::DestroyTest < Minitest::Test
  def test_cancelling_deletes_the_appointment_and_frees_the_slot
    doctor = new_doctor(work_start: 9, work_end: 11)
    appointment = new_appointment(doctor, starts_at: Time.utc(2030, 1, 1, 9))

    response = http(:delete, "/v2/appointments/#{appointment.id}")

    assert_equal 200, response.status
    assert_equal 404, http(:get, "/v2/appointments/#{appointment.id}").status
    slots = http(:get, "/v2/doctors/#{doctor.id}/slots?date=2030-01-01")
    assert_includes json(slots).map { Time.iso8601(_1["starts_at"]) }, Time.utc(2030, 1, 1, 9)
  end

  def test_a_missing_appointment_is_404
    assert_equal 404, http(:delete, "/v2/appointments/999999").status
  end
end
