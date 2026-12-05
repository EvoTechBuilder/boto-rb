# frozen_string_literal: true

# Fixture: the cart of the proposal, without the coupon action (the server does not ship here).
class RendererCartItem < Boto::Schema
  field :id, Integer
  field :name, String
  field :price, BigDecimal
end

module RendererShipping
  def self.quote(items, coupon) = (items.size * 10) + coupon.to_s.size
end

class RendererCart < Boto::Component
  state :open, Boto::Boolean, default: false
  state :items, [RendererCartItem], default: []
  state :coupon, String, required: false
  state :error, String, required: false
  state :link, String, required: false

  computed def total = items.sum(&:price)

  action def apply_coupon; end
  arg :index, Integer
  action def remove(index:); end
  action def checkout; end
end
