# frozen_string_literal: true

require "test_helper"

class Tasks::Boards::TouchTest < Minitest::Test
  def test_each_call_returns_the_next_version
    board = new_board

    assert_equal 1, Tasks::Boards::Touch.call(board.id)
    assert_equal 2, Tasks::Boards::Touch.call(board.id)
    assert_equal 2, Tasks::BoardRepository.find!(board.id).version
  end
end
