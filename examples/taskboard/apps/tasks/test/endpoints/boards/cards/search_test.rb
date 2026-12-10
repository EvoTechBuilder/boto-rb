# frozen_string_literal: true

require "test_helper"

class Tasks::Boards::Cards::SearchTest < Minitest::Test
  def setup
    @member = new_account
    @board = new_board(member: @member)
    @column = new_column(@board)
    new_card(@board, @column, title: "Fix the LOGIN page")
    new_card(@board, @column, title: "Pricing", description: "no login here", position: 1)
  end

  def test_a_member_finds_cards_by_title_or_description
    response = search("login", account: @member)

    assert_equal 200, response.status
    assert_equal ["Fix the LOGIN page", "Pricing"], json(response).map { _1["title"] }
  end

  def test_the_column_filter_narrows_the_result
    response = http(:query, "/boards/#{@board.id}/cards/search", account: @member,
                                                                 body: { text: "login", column_id: new_column(@board, name: "Done").id })

    assert_equal [], json(response)
  end

  def test_a_stranger_is_403
    assert_equal 403, search("login", account: new_account).status
  end

  def test_without_a_token_is_401
    assert_equal 401, search("login", account: nil).status
  end

  private

  def search(text, account:)
    http(:query, "/boards/#{@board.id}/cards/search", account:, body: { text: })
  end
end
