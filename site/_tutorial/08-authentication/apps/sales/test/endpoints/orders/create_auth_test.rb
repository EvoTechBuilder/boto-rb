# frozen_string_literal: true

require "test_helper"

class Sales::Orders::CreateAuthTest < Minitest::Test
  def test_post_orders_without_token_is401
    response = Rack::MockRequest.new(APP).post("/orders", input: %({"product_id":1,"quantity":1}),
                                                          "CONTENT_TYPE" => "application/json")

    assert_equal 401, response.status
  end
end
