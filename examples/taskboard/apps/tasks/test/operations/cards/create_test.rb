# frozen_string_literal: true

require "test_helper"

class Tasks::Cards::CreateTest < Minitest::Test
  def setup
    @board = new_board
    @column = new_column(@board)
  end

  def test_a_new_card_goes_to_the_end_of_its_column
    new_card(@board, @column, title: "first")

    card = create(title: "second")

    assert_equal 1, card.position
    assert_equal @column.id, card.column_id
  end

  def test_publishes_card_created_with_the_new_version
    subscription = listen(@board)

    card = create(title: "Write the docs", description: "all of it")

    message = subscription.pop(timeout: 0)
    assert_equal :card_created, message.event
    assert_equal card.id, message.data["id"]
    assert_equal "all of it", message.data["description"]
    assert_equal 1, message.id
  end

  def test_a_column_of_another_board_is_refused_and_nothing_is_published
    other = new_board(name: "Other")
    subscription = listen(@board)

    result = Tasks::Cards::Create.call(input(new_column(other), "x"), board_id: @board.id)

    assert_equal :column_not_found, result.failure.code
    assert_equal 0, Tasks::CardRepository.count(board_id: @board.id)
    assert_nil subscription.pop(timeout: 0)
  end

  private

  def create(title:, description: nil)
    Tasks::Cards::Create.call(input(@column, title, description:), board_id: @board.id).value
  end

  def input(column, title, description: nil)
    Tasks::CardInputSchema.coerce("column_id" => column.id, "title" => title, "description" => description)
  end
end
