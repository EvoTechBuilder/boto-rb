# frozen_string_literal: true

require "test_helper"

# rubocop:disable Minitest/AssertIncludes -- MembershipRepository.member? is a query, not a collection
class Tasks::Boards::AddMemberTest < Minitest::Test
  def setup_board
    creator = new_account
    board = Tasks::Boards::Start.call(Tasks::BoardInputSchema.coerce("name" => "Sprint 1"),
                                      account_id: creator.id).value
    [board, creator]
  end

  def test_adds_an_account_by_email
    board, _creator = setup_board
    guest = new_account

    result = Tasks::Boards::AddMember.call(Tasks::MemberInputSchema.coerce("email" => guest.email), board_id: board.id)

    assert_predicate result, :success?
    assert Tasks::MembershipRepository.member?(board_id: board.id, account_id: guest.id)
  end

  def test_adding_twice_keeps_one_membership
    board, _creator = setup_board
    guest = new_account
    input = Tasks::MemberInputSchema.coerce("email" => guest.email)

    2.times { Tasks::Boards::AddMember.call(input, board_id: board.id) }

    assert_equal 1, Tasks::MembershipRepository.count(board_id: board.id, account_id: guest.id)
  end

  def test_fails_for_an_unknown_email
    board, _creator = setup_board

    result = Tasks::Boards::AddMember.call(Tasks::MemberInputSchema.coerce("email" => "nobody@example.test"),
                                           board_id: board.id)

    assert_equal :account_not_found, result.failure.code
  end
end

# rubocop:enable Minitest/AssertIncludes
