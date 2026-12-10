# frozen_string_literal: true

require "test_helper"

class Scheduling::V2::Specialties::IndexTest < Minitest::Test
  def test_get_specialties
    new_specialty(name: "Pediatria")

    response = http(:get, "/v2/specialties")

    assert_equal 200, response.status
    assert_includes json(response).map { _1["name"] }, "Pediatria"
  end
end
