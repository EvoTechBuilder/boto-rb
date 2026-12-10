# frozen_string_literal: true

require "test_helper"

class Scheduling::V2::Doctors::IndexTest < Minitest::Test
  def test_get_doctors
    doctor = new_doctor

    response = http(:get, "/v2/doctors")

    assert_equal 200, response.status
    assert_includes json(response).map { _1["id"] }, doctor.id
  end

  def test_filters_by_specialty
    cardiology = new_specialty(name: "Cardiologia")
    doctor = new_doctor(specialty: cardiology)
    new_doctor(specialty: new_specialty(name: "Pediatria"))

    response = http(:get, "/v2/doctors?specialty_id=#{cardiology.id}")

    assert_equal [doctor.id], json(response).map { _1["id"] }
  end
end
