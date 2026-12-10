# frozen_string_literal: true

require "test_helper"

class Tasks::Boards::Cards::MoveTest < Minitest::Test
  def setup
    @member = new_account
    @board = new_board(member: @member)
    @todo = new_column(@board, name: "To do")
    @done = new_column(@board, name: "Done", position: 1)
    @card = new_card(@board, @todo, title: "moving")
  end

  def test_a_member_moves_the_card
    response = move(@card, @done, 0, account: @member)

    assert_equal 200, response.status
    assert_equal @done.id, json(response)["column_id"]
  end

  def test_a_card_of_another_board_is_404
    other = new_board(name: "Other")
    card = new_card(other, new_column(other), title: "elsewhere")

    response = http(:patch, "/boards/#{@board.id}/cards/#{card.id}/move", account: @member,
                                                                         body: { column_id: @done.id, position: 0 })

    assert_equal 404, response.status
  end

  def test_a_column_of_another_board_is_422
    other = new_board(name: "Other")

    assert_equal 422, move(@card, new_column(other), 0, account: @member).status
  end

  def test_a_stranger_is_403
    assert_equal 403, move(@card, @done, 0, account: new_account).status
  end

  private

  def move(card, column, position, account:)
    http(:patch, "/boards/#{@board.id}/cards/#{card.id}/move", account:,
                                                              body: { column_id: column.id, position: })
  end
end
