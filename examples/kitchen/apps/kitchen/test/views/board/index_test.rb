# frozen_string_literal: true

require "test_helper"
require "support/fake_invoker"

class KitchenBoardViewTest < Minitest::Test
  GRILL = 1
  COLD = 2
  BOTH = 3
  STATIONS = %w[grill cold drinks].freeze

  def order(id, station)
    { id:, code: "C#{id}", table_number: id, status: "received", total: BigDecimal("12.50"), placed_at: Time.now,
      items: [{ dish_id: id, name: "Prato #{id}", station:, quantity: 1, unit_price: BigDecimal("12.50") }] }
  end

  # The queue of three orders; each card asks the show endpoint for its own order.
  def board
    orders = [order(GRILL, "grill"), order(COLD, "cold"), order(BOTH, "grill")]
    invoker = FakeInvoker.new(Kitchen::Orders::Show => ->(id:) { orders.find { _1[:id] == id } })
    Kitchen::Views::Board::Index.build({ orders:, stations: STATIONS }, invoker:)
  end

  def test_the_queue_shows_every_order_with_no_filter
    view = board

    assert_equal [GRILL, COLD, BOTH], view.visible_orders.map(&:id)
  end

  def test_a_station_keeps_only_the_orders_with_an_item_from_it
    view = board

    view.filter(station: "grill")

    assert_equal [GRILL, BOTH], view.visible_orders.map(&:id)
  end

  def test_an_empty_station_shows_every_order_again
    view = board
    view.filter(station: "cold")

    view.filter(station: "")

    assert_equal [GRILL, COLD, BOTH], view.visible_orders.map(&:id)
  end

  def test_the_page_renders_one_card_per_visible_order
    view = board
    view.filter(station: "grill")

    html = Boto::Component.render(view)

    assert_equal 2, html.scan("<kitchen-order-card").size
  end

  def test_the_queue_follows_the_orders_channel
    assert_equal ["orders"], board.channels
  end

  def test_queue_changed_runs_the_board_endpoint_again
    rows = [order(COLD, "cold")]
    invoker = FakeInvoker.new(Kitchen::Board::Index => { orders: rows, stations: STATIONS })
    view = Kitchen::Views::Board::Index.build({ orders: [], stations: [] }, invoker:)

    view.queue_changed

    assert_equal [COLD], view.visible_orders.map(&:id)
  end
end
