# frozen_string_literal: true

require "test_helper"

class Scheduling::V2::Doctors::SlotsTest < Minitest::Test
  DAY = "2030-01-01"

  def starts(response) = json(response).map { Time.iso8601(_1["starts_at"]) }

  def test_lists_the_free_slots_of_the_day
    doctor = new_doctor(work_start: 9, work_end: 11)

    response = http(:get, "/v2/doctors/#{doctor.id}/slots?date=#{DAY}")

    assert_equal 200, response.status
    assert_equal [Time.utc(2030, 1, 1, 9), Time.utc(2030, 1, 1, 10)], starts(response)
  end

  def test_leaves_out_booked_slots
    doctor = new_doctor(work_start: 9, work_end: 11)
    new_appointment(doctor, starts_at: Time.utc(2030, 1, 1, 9))

    response = http(:get, "/v2/doctors/#{doctor.id}/slots?date=#{DAY}")

    assert_equal [Time.utc(2030, 1, 1, 10)], starts(response)
  end

  def test_a_missing_doctor_is_404
    response = http(:get, "/v2/doctors/999999/slots?date=#{DAY}")

    assert_equal 404, response.status
  end
end
