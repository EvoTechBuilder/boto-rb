# frozen_string_literal: true

module Shop
  module Components
    # The cart: states and a computed that also run in the browser, and actions that run on the server.
    class Cart < Boto::Component
      selector "shop-cart"

      CATALOG = [
        Catalog::Item.new(1, "Café", BigDecimal("12.50")),
        Catalog::Item.new(2, "Pão de queijo", BigDecimal("4.00")),
        Catalog::Item.new(3, "Suco", BigDecimal("7.90"))
      ].freeze
      COUPONS = { "BLACK10" => BigDecimal("10") }.freeze

      state :items, [Catalog::Item], default: []
      state :coupon, String, required: false
      state :discount, BigDecimal, default: 0
      state :error, String, required: false

      computed def total = items.sum(&:price) - discount

      arg :id, Integer
      action def add(id:)
        item = CATALOG.find { _1.id == id } or return
        return if items.any? { _1.id == id }

        self.items = items + [item]
      end

      arg :index, Integer
      action def remove(index:)
        self.items = items.reject.with_index { |_item, position| position == index }
      end

      action def apply_coupon
        amount = COUPONS[coupon.to_s.strip]
        self.discount = amount || 0
        self.error = amount ? nil : "Cupom inválido"
      end
    end
  end
end
