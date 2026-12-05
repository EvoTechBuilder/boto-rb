# frozen_string_literal: true

# Fixture for the compiler tests: a schema, and a component with every kind of name the subset reads.
class ExpressionTestItem < Boto::Schema
  field :name, String
  field :price, BigDecimal
  field :qty, Integer
  field :active, Boto::Boolean
end

class ExpressionTestCart < Boto::Component
  input :customer_id, Integer

  state :open, Boto::Boolean, default: false
  state :items, [ExpressionTestItem], default: []
  state :tags, [String], default: []
  state :coupon, String, required: false
  state :discount, BigDecimal, default: 0
  state :quantity, Integer, default: 0

  computed def total = items.sum(&:price) - discount
  computed def label = coupon.to_s.strip
  computed def server_total = ApplyCoupon.call
  computed def self_reading = self_reading + 1
  computed def ratio = discount / 4

  computed def two_steps
    self.coupon = nil
    discount
  end
end
