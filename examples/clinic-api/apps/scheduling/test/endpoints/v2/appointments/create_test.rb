# frozen_string_literal: true

require "test_helper"

class Scheduling::V2::Appointments::CreateTest < Minitest::Test
  FUTURE = Time.utc(2030, 1, 1, 10).iso8601

  def book(doctor, starts_at: FUTURE)
    http(:post, "/v2/appointments", body: { doctor_id: doctor.id, patient_name: "Ana", starts_at: })
  end

  def test_books_the_slot_and_copies_the_doctor_price
    doctor = new_doctor(price: BigDecimal("150.00"))

    response = book(doctor)

    assert_equal 200, response.status
    assert_equal BigDecimal("150"), BigDecimal(json(response)["price"].to_s)
  end

  def test_a_slot_already_booked_is_409
    doctor = new_doctor
    new_appointment(doctor, starts_at: Time.utc(2030, 1, 1, 10))

    assert_equal 409, book(doctor).status
  end

  def test_a_race_lost_at_the_insert_is_409
    doctor = new_doctor
    new_appointment(doctor, starts_at: Time.utc(2030, 1, 1, 10))

    # The other request already inserted the row, but this one read the bookings before it.
    response = with_empty_bookings_read { book(doctor) }

    assert_equal 409, response.status
  end

  def test_a_start_off_the_shift_grid_is_422
    response = book(new_doctor, starts_at: Time.utc(2030, 1, 1, 9, 15).iso8601)

    assert_equal 422, response.status
  end

  def test_a_booking_inside_the_minimum_notice_is_422
    response = book(new_doctor, starts_at: (Time.now + 60).iso8601)

    assert_equal 422, response.status
  end

  def test_an_unknown_doctor_is_404
    response = http(:post, "/v2/appointments", body: { doctor_id: 999_999, patient_name: "Ana", starts_at: FUTURE })

    assert_equal 404, response.status
  end

  private

  def with_empty_bookings_read
    repository = Scheduling::AppointmentRepository
    original = repository.method(:where)
    repository.define_singleton_method(:where) { |**| [] }
    yield
  ensure
    repository.define_singleton_method(:where, original)
  end
end
