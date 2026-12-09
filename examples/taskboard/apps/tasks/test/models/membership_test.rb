# frozen_string_literal: true

require "test_helper"

class Tasks::MembershipTest < Minitest::Test
  def valid_attributes
    {
      board_id: 1,
      account_id: 1,
    }
  end

  def test_builds_with_valid_attributes
    model = Tasks::Membership.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_requires_board_id
    assert_raises(Boto::Model::Invalid) { Tasks::Membership.new(**valid_attributes.except(:board_id)) }
  end

  def test_requires_account_id
    assert_raises(Boto::Model::Invalid) { Tasks::Membership.new(**valid_attributes.except(:account_id)) }
  end
end
