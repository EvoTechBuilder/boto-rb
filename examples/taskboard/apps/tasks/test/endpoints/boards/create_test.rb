# frozen_string_literal: true

require "test_helper"

# rubocop:disable Minitest/AssertIncludes -- MembershipRepository.member? is a query, not a collection
class Tasks::Boards::CreateTest < Minitest::Test
  def test_the_creator_becomes_a_member
    account = new_account

    response = http(:post, "/boards", account:, body: { name: "Sprint 1" })

    board_id = json(response)["id"]
    assert_equal 200, response.status
    assert Tasks::MembershipRepository.member?(board_id:, account_id: account.id)
  end
end

# rubocop:enable Minitest/AssertIncludes
