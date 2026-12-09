# frozen_string_literal: true

require "test_helper"

class Storefront::Views::Products::IndexTest < Minitest::Test
  def test_mount_renders_the_products
    products = [{ id: 1, name: "Caneca", price: BigDecimal("19.90") }]

    html = Boto::Component.render(Storefront::Views::Products::Index.build(products))

    assert_includes html, "Caneca - 19.9"
  end
end
