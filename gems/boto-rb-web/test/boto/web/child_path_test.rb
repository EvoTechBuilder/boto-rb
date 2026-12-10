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
require "support/dispatch/badge"
require "support/dispatch/fresh"
require "support/dispatch/live_badge"

# A page is live when it or a component under it, at any depth, subscribes: the stream entry of the page depends on it.
class Boto::Web::ChildPathTest < Minitest::Test
  include WebAppHelpers

  REGISTRY = Boto::Web::Registry.new(components: [DispatchBadge])

  def setup
    runtime = Boto::Web::Runtime.build(namespace: ShopProject, env: ENV_HASH, environment: "test", options: {},
                                       layout: ShopLayout::LAYOUT)
    @child_path = Boto::Web::ChildPath.new(renderer: runtime.renderer, registry: runtime.registry,
                                           layouts: runtime.layouts)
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

  def test_a_layout_path_reaches_the_component_its_layout_renders
    assert_equal DispatchBadge, layout_path.class_at(DispatchPage, ["_layout", "dispatch-badge:0"])
  end

  def test_a_selector_the_layout_does_not_render_is_refused
    error = assert_raises(Boto::Web::Snapshot::Invalid) do
      layout_path.class_at(DispatchPage, ["_layout", "dispatch-other:0"])
    end

    assert_includes error.message, "not in the layout"
  end

  def test_a_view_with_no_layout_refuses_the_layout_path
    view = Class.new(Boto::View) { layout false }

    assert_raises(Boto::Web::Snapshot::Invalid) { layout_path.class_at(view, ["_layout", "dispatch-badge:0"]) }
  end

  def test_a_view_is_live_through_a_component_of_its_layout
    assert live_path("<dispatch-live count=\"1\"></dispatch-live>").live_below?(DispatchFresh)
  end

  def test_a_view_whose_layout_has_no_live_component_is_not_live
    refute live_path("<p>sem</p>").live_below?(DispatchFresh)
  end

  def layout_path
    layouts = layouts_for('<dispatch-badge count="1"></dispatch-badge>', REGISTRY)
    Boto::Web::ChildPath.new(renderer: nil, registry: REGISTRY, layouts:)
  end

  def live_path(layout)
    registry = Boto::Web::Registry.new(components: [DispatchLiveBadge], views: [DispatchFresh])
    renderer = Boto::Web::Renderer.new(snapshot: nil, registry:)
    Boto::Web::ChildPath.new(renderer:, registry:, layouts: layouts_for(layout, registry))
  end

  def layouts_for(source, registry)
    template = Boto::Web::Layouts::Template.compile(source, registry:)
    Boto::Web::Layouts.new({ application: template }, [], registry)
  end

  # Replaces only the template's children: the walk is the one under test, the templates are not.
  class ChildPathWithTree < Boto::Web::ChildPath
    def initialize(tree)
      super(renderer: nil, registry: nil, layouts: nil)
      @tree = tree
    end

    def children_of(klass) = @tree.fetch(klass, [])
  end
end
