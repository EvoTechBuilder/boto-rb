# frozen_string_literal: true

require "test_helper"

class Scheduling::AppointmentRepositoryTest < Minitest::Test
  def test_create_and_find
    appointment = new_appointment(new_doctor, starts_at: Time.utc(2030, 1, 1, 10))

    assert_equal "Ana", Scheduling::AppointmentRepository.find!(appointment.id).patient_name
  end
end
