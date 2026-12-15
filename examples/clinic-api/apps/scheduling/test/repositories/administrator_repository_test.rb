# frozen_string_literal: true

require "test_helper"

class Scheduling::AdministratorRepositoryTest < Minitest::Test
  def test_create_and_find_by_email
    admin = Scheduling::AdministratorRepository.create(email: "ana@example.test", password_digest: "x" * 64,
                                                       demo: false)

    assert_equal admin.id, Scheduling::AdministratorRepository.find_by(:email, "ana@example.test").id
  end
end
