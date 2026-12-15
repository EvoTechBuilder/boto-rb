# frozen_string_literal: true

require "test_helper"

# rubocop:disable Minitest/AssertIncludes -- MembershipRepository.member? is a query, not a collection
class Tasks::Boards::StartTest < Minitest::Test
  def test_creates_the_board_with_its_creator_as_member
    creator = new_account

    board = Tasks::Boards::Start.call(Tasks::BoardInputSchema.coerce("name" => "Sprint 1"),
                                      account_id: creator.id).value

    assert_equal "Sprint 1", board.name
    assert Tasks::MembershipRepository.member?(board_id: board.id, account_id: creator.id)
  end
end

# rubocop:enable Minitest/AssertIncludes
