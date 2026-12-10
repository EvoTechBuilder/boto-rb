# frozen_string_literal: true

require "test_helper"

class Scheduling::SpecialtyTest < Minitest::Test
  def valid_attributes
    {
      name: "x",
    }
  end

  def test_builds_with_valid_attributes
    model = Scheduling::Specialty.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_requires_name
    assert_raises(Boto::Model::Invalid) { Scheduling::Specialty.new(**valid_attributes.except(:name)) }
  end

  def test_name_rejects_more_than_120_characters
    assert_raises(Boto::Model::Invalid) { Scheduling::Specialty.new(**valid_attributes.merge(name: "x" * 121)) }
  end
end
