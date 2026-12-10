# frozen_string_literal: true

require "test_helper"

class Tasks::ColumnRepositoryTest < Minitest::Test
  def test_where_returns_the_columns_of_a_board_in_position_order
    board = new_board
    done = new_column(board, name: "Done", position: 2)
    todo = new_column(board, name: "To do", position: 0)
    new_column(new_board(name: "Other"), name: "Elsewhere")

    ids = Tasks::ColumnRepository.where(board_id: board.id, order: :position).map(&:id)

    assert_equal [todo.id, done.id], ids
  end
end
