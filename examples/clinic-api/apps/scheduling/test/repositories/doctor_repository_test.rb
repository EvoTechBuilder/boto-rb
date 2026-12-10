# frozen_string_literal: true

require "test_helper"

class Scheduling::DoctorRepositoryTest < Minitest::Test
  def test_create_and_find
    doctor = new_doctor

    assert_equal doctor.id, Scheduling::DoctorRepository.find!(doctor.id).id
  end
end
