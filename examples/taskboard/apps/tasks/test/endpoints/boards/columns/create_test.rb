# frozen_string_literal: true

require "test_helper"

class Tasks::Boards::Columns::CreateTest < Minitest::Test
  def setup
    @member = new_account
    @board = new_board(member: @member)
  end

  def test_a_new_column_goes_to_the_end
    new_column(@board, name: "To do", position: 0)

    response = http(:post, "/boards/#{@board.id}/columns", account: @member, body: { name: "Doing" })

    assert_equal 200, response.status
    assert_equal 1, json(response)["position"]
  end

  def test_a_stranger_is_403
    response = http(:post, "/boards/#{@board.id}/columns", account: new_account, body: { name: "Doing" })

    assert_equal 403, response.status
    assert_equal 0, Tasks::ColumnRepository.count(board_id: @board.id)
  end
end
