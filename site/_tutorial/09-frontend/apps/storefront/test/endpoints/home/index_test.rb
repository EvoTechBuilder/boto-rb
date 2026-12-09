# frozen_string_literal: true

require "test_helper"

class StorefrontHomeIndexTest < Minitest::Test
  def test_call_returns_the_counter_at_zero
    assert_equal({ count: 0 }, Storefront::Home::Index.new.call)
  end
end
