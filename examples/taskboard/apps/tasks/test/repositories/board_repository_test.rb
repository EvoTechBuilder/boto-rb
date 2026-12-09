# frozen_string_literal: true

require "test_helper"

class Tasks::BoardRepositoryTest < Minitest::Test
  def test_create_and_find
    board = Tasks::BoardRepository.create(name: "Sprint 1")

    assert_equal "Sprint 1", Tasks::BoardRepository.find!(board.id).name
  end
end
