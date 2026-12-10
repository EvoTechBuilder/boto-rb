# frozen_string_literal: true

require "test_helper"

class Tasks::Boards::Columns::IndexTest < Minitest::Test
  def setup
    @member = new_account
    @board = new_board(member: @member)
    done = new_column(@board, name: "Done", position: 1)
    todo = new_column(@board, name: "To do", position: 0)
    new_card(@board, done, title: "shipped", position: 0)
    new_card(@board, todo, title: "second", position: 1)
    new_card(@board, todo, title: "first", position: 0)
  end

  def test_a_member_gets_the_columns_and_their_cards_in_order
    response = http(:get, "/boards/#{@board.id}/columns", account: @member)

    assert_equal 200, response.status
    columns = json(response)["columns"]
    assert_equal ["To do", "Done"], columns.map { _1["name"] }
    assert_equal ["first", "second"], columns.first["cards"].map { _1["title"] }
  end

  def test_a_stranger_is_403
    assert_equal 403, http(:get, "/boards/#{@board.id}/columns", account: new_account).status
  end

  def test_without_a_token_is_401
    assert_equal 401, http(:get, "/boards/#{@board.id}/columns").status
  end
end
