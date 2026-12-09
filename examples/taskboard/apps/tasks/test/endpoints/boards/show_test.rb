# frozen_string_literal: true

require "test_helper"

class Tasks::Boards::ShowTest < Minitest::Test
  def setup
    @board = Tasks::BoardRepository.create(name: "Sprint 1")
    @member = new_account
    Tasks::MembershipRepository.create(board_id: @board.id, account_id: @member.id)
  end

  def test_a_member_sees_the_board
    response = http(:get, "/boards/#{@board.id}", account: @member)

    assert_equal 200, response.status
    assert_equal "Sprint 1", json(response)["name"]
  end

  def test_a_stranger_is_403
    assert_equal 403, http(:get, "/boards/#{@board.id}", account: new_account).status
  end

  def test_without_a_token_is_401
    assert_equal 401, http(:get, "/boards/#{@board.id}").status
  end
end
