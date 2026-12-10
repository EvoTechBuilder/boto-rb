# frozen_string_literal: true

require "test_helper"

class Tasks::ColumnTest < Minitest::Test
  def valid_attributes
    {
      name: "x",
      position: 1,
      board_id: 1,
    }
  end

  def test_builds_with_valid_attributes
    model = Tasks::Column.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_requires_name
    assert_raises(Boto::Model::Invalid) { Tasks::Column.new(**valid_attributes.except(:name)) }
  end

  def test_requires_position
    assert_raises(Boto::Model::Invalid) { Tasks::Column.new(**valid_attributes.except(:position)) }
  end

  def test_requires_board_id
    assert_raises(Boto::Model::Invalid) { Tasks::Column.new(**valid_attributes.except(:board_id)) }
  end

  def test_name_rejects_more_than_80_characters
    assert_raises(Boto::Model::Invalid) { Tasks::Column.new(**valid_attributes.merge(name: "x" * 81)) }
  end

  def test_position_rejects_a_string
    assert_raises(Boto::Model::Invalid) { Tasks::Column.new(**valid_attributes.merge(position: "1")) }
  end
end
