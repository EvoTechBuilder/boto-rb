# frozen_string_literal: true

require "test_helper"

class Tasks::CardTest < Minitest::Test
  def valid_attributes
    {
      board_id: 1,
      column_id: 1,
      title: "x",
      description: "x",
      position: 1,
    }
  end

  def test_builds_with_valid_attributes
    model = Tasks::Card.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_requires_board_id
    assert_raises(Boto::Model::Invalid) { Tasks::Card.new(**valid_attributes.except(:board_id)) }
  end

  def test_requires_column_id
    assert_raises(Boto::Model::Invalid) { Tasks::Card.new(**valid_attributes.except(:column_id)) }
  end

  def test_requires_title
    assert_raises(Boto::Model::Invalid) { Tasks::Card.new(**valid_attributes.except(:title)) }
  end

  def test_requires_position
    assert_raises(Boto::Model::Invalid) { Tasks::Card.new(**valid_attributes.except(:position)) }
  end

  def test_title_rejects_more_than_200_characters
    assert_raises(Boto::Model::Invalid) { Tasks::Card.new(**valid_attributes.merge(title: "x" * 201)) }
  end

  def test_position_rejects_a_string
    assert_raises(Boto::Model::Invalid) { Tasks::Card.new(**valid_attributes.merge(position: "1")) }
  end
end
