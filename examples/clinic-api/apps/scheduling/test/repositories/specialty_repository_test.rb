# frozen_string_literal: true

require "test_helper"

class Scheduling::SpecialtyRepositoryTest < Minitest::Test
  def test_create_and_find
    specialty = new_specialty(name: "Pediatria")

    assert_equal "Pediatria", Scheduling::SpecialtyRepository.find!(specialty.id).name
  end
end
