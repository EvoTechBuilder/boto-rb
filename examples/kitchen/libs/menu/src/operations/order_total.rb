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
    return failure(:invalid_line, "each line needs a price >= 0 and a quantity >= 1") unless @lines.all? { valid_line?(_1) }

    success(@lines.sum(BigDecimal("0")) { |line| line[:price] * line[:quantity] }.round(CENTS))
  end

  private

  def valid_line?(line)
    line[:price].is_a?(BigDecimal) && !line[:price].negative? && line[:quantity].is_a?(Integer) && line[:quantity].positive?
  end
end
