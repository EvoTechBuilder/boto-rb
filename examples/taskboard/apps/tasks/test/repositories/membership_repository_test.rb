# frozen_string_literal: true

require "test_helper"

# rubocop:disable Minitest/AssertIncludes, Minitest/RefuteIncludes -- MembershipRepository.member? is a query, not a collection
class Tasks::MembershipRepositoryTest < Minitest::Test
  def test_member_is_true_only_for_a_joined_account
    board = Tasks::BoardRepository.create(name: "Sprint 1")
    member = new_account
    stranger = new_account
    Tasks::MembershipRepository.create(board_id: board.id, account_id: member.id)

    assert Tasks::MembershipRepository.member?(board_id: board.id, account_id: member.id)
    refute Tasks::MembershipRepository.member?(board_id: board.id, account_id: stranger.id)
  end
end

# rubocop:enable Minitest/AssertIncludes, Minitest/RefuteIncludes
