# frozen_string_literal: true

require "test_helper"

class Catalog::ProductTest < Minitest::Test
  def valid_attributes
    {
      name: "x",
      price: BigDecimal("1.5"),
    }
  end

  def test_builds_with_valid_attributes
    model = Catalog::Product.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_requires_name
    assert_raises(Boto::Model::Invalid) { Catalog::Product.new(**valid_attributes.except(:name)) }
  end

  def test_requires_price
    assert_raises(Boto::Model::Invalid) { Catalog::Product.new(**valid_attributes.except(:price)) }
  end

  def test_name_rejects_more_than_120_characters
    assert_raises(Boto::Model::Invalid) { Catalog::Product.new(**valid_attributes.merge(name: "x" * 121)) }
  end

  def test_price_rejects_a_string
    assert_raises(Boto::Model::Invalid) { Catalog::Product.new(**valid_attributes.merge(price: "1")) }
  end
end
