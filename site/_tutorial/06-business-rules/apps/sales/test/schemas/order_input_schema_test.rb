# frozen_string_literal: true

require "test_helper"

class Sales::OrderInputSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    input = Sales::OrderInputSchema.coerce("product_id" => 1, "quantity" => 2)

    assert_equal 1, input.product_id
    assert_equal 2, input.quantity
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::OrderInputSchema.coerce("product_id" => 1, "quantity" => "dois") }
  end
end
