# frozen_string_literal: true

require "test_helper"
require "stringio"
require "support/web_app_helpers"
require "support/shop_layout"
require "support/shop/src/schemas/product_schema"
require "support/shop/src/endpoints/products/show"
require "support/shop/src/views/products/show"
require "support/shop/src/schemas/me_schema"
require "support/shop/src/schemas/stock_schema"
require "support/shop/src/endpoints/me/show"
require "support/shop/src/endpoints/products/stock"
require "support/shop/src/components/current_user"
require "support/shop/src/components/stock_badge"

# A child with a source refreshes by running its endpoint with its inputs: a success mounts the new return, and a
# refused one keeps the component's state and logs the error, answering the refresh without changes.
class Boto::Web::DispatcherSourceTest < Minitest::Test
  include WebAppHelpers

  # Answers the endpoint as the request's invoker would: the stock of product 9 is refused.
  class FakeInvoker
    def call(_klass, **params)
      raise Boto::Error::Forbidden, "closed" if params[:id] == 9

      { count: params[:id] * 10 }
    end

    # The commands the invoker's browser queued: none, as a refresh never queues one.
    def commands = Boto::Web::Browser::NO_QUEUED
  end

  def setup
    @errors = StringIO.new
    @runtime = Boto::Web::Runtime.build(namespace: ShopProject, env: ENV_HASH, environment: "test", options: {},
                                        layout: ShopLayout::LAYOUT)
    @snapshot = Boto::Web::Snapshot.build(env: ENV_HASH, environment: "test", ttl: 3600)
    @dispatcher = Boto::Web::Dispatcher.new(snapshot: @snapshot, renderer: @runtime.renderer,
                                            registry: @runtime.registry, layouts: @runtime.layouts, error_output: @errors)
  end

  def test_a_refresh_mounts_the_new_return_of_the_source
    status, body = refresh(product_id: 1)

    assert_equal 200, status
    assert_equal({ "stock" => { count: 10 } }, body["states"])
    assert_empty @errors.string
  end

  def test_a_refused_refresh_keeps_the_state_and_logs_the_error
    status, body = refresh(product_id: 9)

    assert_equal 200, status
    assert_empty body["states"]
    assert_includes @errors.string, "ShopProject::Components::StockBadge: refresh kept its state"
    assert_includes @errors.string, "closed"
  end

  private

  def refresh(product_id:)
    @dispatcher.call({ "v" => 1, "kind" => "refresh", "view" => view_token, "path" => ["boto-stock-badge:0"],
                       "component" => component_token, "changed" => {}, "inputs" => { "product_id" => product_id } },
                     invoker: FakeInvoker.new)
  end

  def view_token
    @snapshot.dump(ShopProject::Views::Products::Show.build({ id: 1, name: "Caneca" }, params: { id: 1 }))
  end

  def component_token
    @snapshot.dump(ShopProject::Components::StockBadge.build(product_id: 1, invoker: FakeInvoker.new))
  end
end
