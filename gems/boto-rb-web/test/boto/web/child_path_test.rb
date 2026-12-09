# frozen_string_literal: true

require "test_helper"
require "support/web_app_helpers"
require "support/shop_layout"
require "support/shop/src/schemas/product_schema"
require "support/shop/src/endpoints/products/show"
require "support/shop/src/views/products/show"
require "support/shop/src/schemas/me_schema"
require "support/shop/src/schemas/stock_schema"
require "support/shop/src/endpoints/me/show"
require "support/shop/src/endpoints/products/stock"
require "support/shop/src/components/stock_badge"
require "support/shop/src/components/current_user"

# A page is live when it or a component under it, at any depth, subscribes: the stream entry of the page depends on it.
class Boto::Web::ChildPathTest < Minitest::Test
  include WebAppHelpers

  def setup
    runtime = Boto::Web::Runtime.build(namespace: ShopProject, env: ENV_HASH, environment: "test", options: {},
                                       layout: ShopLayout::LAYOUT)
    @child_path = Boto::Web::ChildPath.new(renderer: runtime.renderer, registry: runtime.registry)
  end

  def test_a_view_that_subscribes_is_live
    assert @child_path.live_below?(ShopProject::Views::Products::Show)
  end

  def test_a_component_that_subscribes_is_live
    assert @child_path.live_below?(ShopProject::Components::StockBadge)
  end

  def test_a_page_is_live_through_a_child_that_subscribes
    path = ChildPathWithTree.new({ ShopProject::Components::CurrentUser => [ShopProject::Components::StockBadge] })

    assert path.live_below?(ShopProject::Components::CurrentUser)
  end

  def test_a_page_with_no_live_part_is_not_live
    path = ChildPathWithTree.new({ ShopProject::Components::CurrentUser => [] })

    refute path.live_below?(ShopProject::Components::CurrentUser)
  end

  def test_a_cycle_of_children_ends
    path = ChildPathWithTree.new({ ShopProject::Components::CurrentUser => [ShopProject::Components::CurrentUser] })

    refute path.live_below?(ShopProject::Components::CurrentUser)
  end

  # Replaces only the template's children: the walk is the one under test, the templates are not.
  class ChildPathWithTree < Boto::Web::ChildPath
    def initialize(tree)
      super(renderer: nil, registry: nil)
      @tree = tree
    end

    def children_of(klass) = @tree.fetch(klass, [])
  end
end
