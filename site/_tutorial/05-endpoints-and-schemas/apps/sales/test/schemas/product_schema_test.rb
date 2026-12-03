# frozen_string_literal: true

require "test_helper"

class Sales::ProductSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    product = Sales::ProductSchema.coerce("id" => 1, "name" => "Caneca", "price" => "19.90")

    assert_equal 1, product.id
    assert_equal "Caneca", product.name
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::ProductSchema.coerce("id" => "abc", "name" => "Caneca", "price" => "19.90") }
  end
end
