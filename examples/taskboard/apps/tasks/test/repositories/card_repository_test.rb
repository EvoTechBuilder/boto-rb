# frozen_string_literal: true

require "test_helper"

class Tasks::CardRepositoryTest < Minitest::Test
  def setup
    @board = new_board
    @column = new_column(@board)
  end

  def test_search_matches_the_title_or_the_description_ignoring_case
    by_title = new_card(@board, @column, title: "Fix the LOGIN page")
    by_description = new_card(@board, @column, title: "Copy", description: "login copy", position: 1)
    new_card(@board, @column, title: "Unrelated", position: 2)

    assert_equal [by_title.id, by_description.id], search("login")
  end

  def test_search_treats_percent_and_underscore_as_plain_characters
    percent = new_card(@board, @column, title: "50% done")
    new_card(@board, @column, title: "50 done", position: 1)
    underscore = new_card(@board, @column, title: "a_b", position: 2)
    new_card(@board, @column, title: "axb", position: 3)

    assert_equal [percent.id], search("50%")
    assert_equal [underscore.id], search("a_b")
  end

  def test_search_narrows_to_one_column_when_asked
    done = new_column(@board, name: "Done", position: 1)
    new_card(@board, @column, title: "login todo")
    in_done = new_card(@board, done, title: "login done")

    assert_equal [in_done.id],
                 Tasks::CardRepository.search(board_id: @board.id, text: "login", column_id: done.id).map(&:id)
  end

  def test_search_never_returns_cards_of_another_board
    other = new_board(name: "Other")
    new_card(other, new_column(other), title: "login elsewhere")

    assert_empty search("login")
  end

  private

  def search(text) = Tasks::CardRepository.search(board_id: @board.id, text:).map(&:id)
end
