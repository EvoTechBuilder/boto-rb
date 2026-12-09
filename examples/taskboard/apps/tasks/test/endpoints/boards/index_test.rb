# frozen_string_literal: true

require "test_helper"

class Tasks::Boards::IndexTest < Minitest::Test
  def test_lists_only_the_boards_the_account_belongs_to
    account = new_account
    mine = Tasks::BoardRepository.create(name: "Mine")
    theirs = Tasks::BoardRepository.create(name: "Theirs")
    Tasks::MembershipRepository.create(board_id: mine.id, account_id: account.id)
    Tasks::MembershipRepository.create(board_id: theirs.id, account_id: new_account.id)

    response = http(:get, "/boards", account:)

    assert_equal ["Mine"], json(response).map { _1["name"] }
  end

  def test_without_a_token_is_401
    assert_equal 401, http(:get, "/boards").status
  end
end
