# frozen_string_literal: true

require "securerandom"

# Places an order and its lines in one transaction; the price of each line is the dish's price at this moment. The
# event goes out after the commit, because publish refuses to run inside a transaction.
class Kitchen::Orders::Place < Boto::Operation
  repositories :order_repository, :dish_repository, :order_item_repository
  include Kitchen::Orders::Announce

  CODE_ALPHABET = [*"A".."Z", *"0".."9"].freeze
  CODE_LENGTH = 6
  FIRST_STATUS = Menu::OrderStatus::STATUSES.first

  def call
    return failure(:invalid, "an order needs at least one item") if lines.empty?

    dishes = dishes_by_id
    return failure(:invalid, "unknown dish") unless dishes.size == dish_ids.size

    order = order_repository.transaction { create_order(dishes) }
    data = Kitchen::Orders::Present.call(order)
    announce(data)
    success(data)
  end

  private

  def lines = input[:items]

  def dish_ids = lines.map { _1[:dish_id] }.uniq

  def dishes_by_id = dish_repository.where(id: dish_ids).to_h { [_1.id, _1] }

  def create_order(dishes)
    order = order_repository.create(table_number: input[:table_number], code: new_code, status: FIRST_STATUS)
    lines.each { create_line(order, dishes.fetch(_1[:dish_id]), _1[:quantity]) }
    order
  end

  def create_line(order, dish, quantity)
    order_item_repository.create(order_id: order.id, dish_id: dish.id, quantity:, unit_price: dish.price)
  end

  # Random enough for a table ticket; the unique index on code turns a rare clash into an error, not a duplicate.
  def new_code = Array.new(CODE_LENGTH) { CODE_ALPHABET[SecureRandom.random_number(CODE_ALPHABET.size)] }.join
end
