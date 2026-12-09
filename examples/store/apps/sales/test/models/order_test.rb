# frozen_string_literal: true

require "test_helper"

class Sales::OrderTest < Minitest::Test
  def valid_attributes
    {
      product_id: 1,
      quantity: 1,
    }
  end

  def test_builds_with_valid_attributes
    model = Sales::Order.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_requires_product_id
    assert_raises(Boto::Model::Invalid) { Sales::Order.new(**valid_attributes.except(:product_id)) }
  end

  def test_requires_quantity
    assert_raises(Boto::Model::Invalid) { Sales::Order.new(**valid_attributes.except(:quantity)) }
  end

  def test_quantity_rejects_a_string
    assert_raises(Boto::Model::Invalid) { Sales::Order.new(**valid_attributes.merge(quantity: "1")) }
  end
end
