# frozen_string_literal: true

require "test_helper"

class Tasks::Cards::MoveTest < Minitest::Test
  def setup
    @board = new_board
    @todo = new_column(@board, name: "To do", position: 0)
    @done = new_column(@board, name: "Done", position: 1)
    @first = new_card(@board, @todo, title: "first", position: 0)
    @second = new_card(@board, @todo, title: "second", position: 1)
    @finished = new_card(@board, @done, title: "finished", position: 0)
  end

  def test_moving_to_another_column_renumbers_both_columns
    move(@first, @done, 0)

    assert_equal [[@first.id, 0], [@finished.id, 1]], positions(@done)
    assert_equal [[@second.id, 0]], positions(@todo)
  end

  def test_reordering_inside_one_column
    move(@second, @todo, 0)

    assert_equal [[@second.id, 0], [@first.id, 1]], positions(@todo)
  end

  def test_a_position_past_the_end_puts_the_card_last
    move(@first, @done, 9)

    assert_equal [[@finished.id, 0], [@first.id, 1]], positions(@done)
  end

  def test_publishes_card_moved_on_the_board_channel_with_the_version
    subscription = listen(@board)
    listen_other = listen(new_board(name: "Other"))

    move(@first, @done, 0)

    message = subscription.pop(timeout: 0)
    assert_equal :card_moved, message.event
    assert_equal @first.id, message.data["id"]
    assert_equal @done.id, message.data["column_id"]
    assert_equal 1, message.id
    assert_nil listen_other.pop(timeout: 0)
  end

  def test_a_card_of_another_board_is_not_found_and_does_not_move
    other = new_board(name: "Other")
    card = new_card(other, new_column(other), title: "elsewhere")

    result = Tasks::Cards::Move.call(input(@done, 0), board_id: @board.id, card_id: card.id)

    assert_equal :card_not_found, result.failure.code
  end

  def test_a_column_of_another_board_is_refused
    other = new_board(name: "Other")

    result = Tasks::Cards::Move.call(input(new_column(other), 0), board_id: @board.id, card_id: @first.id)

    assert_equal :column_not_found, result.failure.code
    assert_equal [[@first.id, 0], [@second.id, 1]], positions(@todo)
  end

  private

  def move(card, column, position)
    Tasks::Cards::Move.call(input(column, position), board_id: @board.id, card_id: card.id).value
  end

  def input(column, position) = Tasks::CardMoveInputSchema.coerce("column_id" => column.id, "position" => position)

  def positions(column)
    Tasks::CardRepository.where(column_id: column.id, order: %i[position id]).map { [_1.id, _1.position] }
  end
end
