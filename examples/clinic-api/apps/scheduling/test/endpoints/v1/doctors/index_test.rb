# frozen_string_literal: true

require "test_helper"

class Scheduling::V1::Doctors::IndexTest < Minitest::Test
  def test_get_doctors_with_the_specialty_name
    new_doctor(specialty: new_specialty(name: "Cardiologia"))

    response = http(:get, "/v1/doctors")

    assert_equal 200, response.status
    assert_equal "Cardiologia", json(response).last["specialty"]
    assert_nil json(response).last["specialty_id"]
  end

  def test_answers_with_the_deprecation_headers
    response = http(:get, "/v1/doctors")

    assert response.headers["Deprecation"]
    assert_equal "Wed, 30 Jun 2027 00:00:00 GMT", response.headers["Sunset"]
  end
end
