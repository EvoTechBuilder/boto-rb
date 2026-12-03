# frozen_string_literal: true

require "test_helper"

class Sales::OrderSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    order = Sales::OrderSchema.coerce("id" => 1, "product_id" => 1, "quantity" => 2)

    assert_equal 1, order.id
    assert_equal 2, order.quantity
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::OrderSchema.coerce("id" => "um", "product_id" => 1, "quantity" => 2) }
  end
end
