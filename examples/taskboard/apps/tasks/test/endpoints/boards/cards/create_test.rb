# frozen_string_literal: true

require "test_helper"

class Tasks::Boards::Cards::CreateTest < Minitest::Test
  def setup
    @member = new_account
    @board = new_board(member: @member)
    @column = new_column(@board)
  end

  def test_a_member_adds_a_card_to_a_column_of_the_board
    response = http(:post, "/boards/#{@board.id}/cards", account: @member,
                                                         body: { column_id: @column.id, title: "Write tests" })

    assert_equal 200, response.status
    assert_equal "Write tests", json(response)["title"]
    assert_equal 1, Tasks::CardRepository.count(board_id: @board.id)
  end

  def test_a_column_of_another_board_is422
    other = new_board(name: "Other")
    response = http(:post, "/boards/#{@board.id}/cards", account: @member,
                                                         body: { column_id: new_column(other).id, title: "x" })

    assert_equal 422, response.status
  end

  def test_a_stranger_is403
    response = http(:post, "/boards/#{@board.id}/cards", account: new_account,
                                                         body: { column_id: @column.id, title: "x" })

    assert_equal 403, response.status
  end
end
