# frozen_string_literal: true

require "test_helper"

class Backoffice::Components::StockBadgeTest < Minitest::Test
  def test_restock_adds_to_the_count
    badge = Backoffice::Components::StockBadge.build(count: 2)

    badge.restock(by: 1)

    assert_equal 3, badge.count
  end
end
