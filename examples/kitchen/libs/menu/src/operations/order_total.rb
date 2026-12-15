# frozen_string_literal: true

# The total of an order in money: each line is { price: BigDecimal, quantity: Integer }, rounded to the cent.
class Menu::OrderTotal < Boto::Operation
  CENTS = 2

  def initialize(lines)
    super()
    @lines = lines
  end

  def call
    return failure(:empty_order, "an order needs at least one item") if @lines.empty?
    return failure(:invalid_line, "each line needs a price >= 0 and a quantity >= 1") unless @lines.all? do |line|
      valid_line?(line)
    end

    success(@lines.sum(BigDecimal("0")) { |line| line[:price] * line[:quantity] }.round(CENTS))
  end

  private

  def valid_line?(line)
    price, quantity = line.values_at(:price, :quantity)
    price.is_a?(BigDecimal) && !price.negative? && quantity.is_a?(Integer) && quantity.positive?
  end
end
