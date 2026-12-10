# frozen_string_literal: true

require "test_helper"

class Scheduling::V1::Appointments::CreateTest < Minitest::Test
  def book(doctor, time: "10:00")
    http(:post, "/v1/appointments", body: { doctor_id: doctor.id, patient_name: "Ana", date: "2030-01-01", time: })
  end

  def test_books_from_the_date_and_the_time
    response = book(new_doctor)

    assert_equal 200, response.status
    assert_equal Time.utc(2030, 1, 1, 10), Time.iso8601(json(response)["starts_at"])
  end

  def test_a_booked_time_is_409
    doctor = new_doctor
    new_appointment(doctor, starts_at: Time.utc(2030, 1, 1, 10))

    assert_equal 409, book(doctor).status
  end

  def test_an_invalid_time_is_422
    assert_equal 422, book(new_doctor, time: "25:00").status
  end

  def test_answers_with_the_deprecation_headers
    assert book(new_doctor).headers["Deprecation"]
  end
end
