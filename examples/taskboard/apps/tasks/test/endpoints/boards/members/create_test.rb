# frozen_string_literal: true

require "test_helper"

# rubocop:disable Minitest/AssertIncludes -- MembershipRepository.member? is a query, not a collection
class Tasks::Boards::Members::CreateTest < Minitest::Test
  def setup
    @board = Tasks::BoardRepository.create(name: "Sprint 1")
    @member = new_account
    Tasks::MembershipRepository.create(board_id: @board.id, account_id: @member.id)
  end

  def add(account, email)
    http(:post, "/boards/#{@board.id}/members", account:, body: { email: })
  end

  def test_a_member_adds_another_account_by_email
    guest = new_account

    response = add(@member, guest.email)

    assert_equal 200, response.status
    assert Tasks::MembershipRepository.member?(board_id: @board.id, account_id: guest.id)
  end

  def test_a_stranger_is403
    assert_equal 403, add(new_account, new_account.email).status
  end

  def test_an_unknown_email_is422
    assert_equal 422, add(@member, "nobody@example.test").status
  end
end

# rubocop:enable Minitest/AssertIncludes
