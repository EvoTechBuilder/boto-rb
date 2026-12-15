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

# The live children of a stream: their channels come from the signed snapshots the browser sends, not from the browser.
class Boto::Web::ChildChannelsTest < Minitest::Test
  include WebAppHelpers

  SHOW = ShopProject::Views::Products::Show
  BADGE_PATH = ["boto-stock-badge:0"].freeze
  USER_PATH = ["boto-current-user:0"].freeze

  def setup
    runtime = Boto::Web::Runtime.build(namespace: ShopProject, env: ENV_HASH, environment: "test", options: {},
                                       layout: ShopLayout::LAYOUT)
    @snapshot = runtime.snapshot
    child_path = Boto::Web::ChildPath.new(renderer: runtime.renderer, registry: runtime.registry,
                                          layouts: runtime.layouts)
    @children = Boto::Web::ChildChannels.new(snapshot: @snapshot, child_path:)
  end

  def test_the_channels_of_a_child_come_from_the_inputs_of_its_snapshot
    assert_equal [[BADGE_PATH, ["stock:3"]]], @children.call(SHOW, [entry(BADGE_PATH, badge(3))])
  end

  def test_a_child_without_subscribe_has_no_channels
    user = @snapshot.dump(ShopProject::Components::CurrentUser.new({}))

    assert_equal [[USER_PATH, []]], @children.call(SHOW, [entry(USER_PATH, user)])
  end

  def test_a_tampered_snapshot_is_refused
    tampered = badge(3).sub(/.\z/) { |last| last == "A" ? "B" : "A" }

    assert_raises(Boto::Web::Snapshot::Error) { @children.call(SHOW, [entry(BADGE_PATH, tampered)]) }
  end

  def test_a_snapshot_of_another_component_is_refused_at_the_path_of_the_child
    assert_raises(Boto::Web::Snapshot::Invalid) { @children.call(SHOW, [entry(USER_PATH, badge(3))]) }
  end

  def test_a_path_the_view_does_not_render_is_refused
    assert_raises(Boto::Web::Snapshot::Invalid) { @children.call(SHOW, [entry(["nope:0"], badge(3))]) }
  end

  def test_a_malformed_entry_is_refused
    assert_raises(Boto::Web::Snapshot::Invalid) { @children.call(SHOW, ["badge"]) }
    assert_raises(Boto::Web::Snapshot::Invalid) { @children.call(SHOW, [{ "path" => [], "snapshot" => badge(3) }]) }
    assert_raises(Boto::Web::Snapshot::Invalid) { @children.call(SHOW, [{ "path" => BADGE_PATH, "snapshot" => 1 }]) }
  end

  def test_the_components_must_be_a_list
    assert_raises(Boto::Web::Snapshot::Invalid) { @children.call(SHOW, { "path" => BADGE_PATH }) }
  end

  def test_refuses_more_children_than_a_page_has
    requested = Array.new(Boto::Web::ChildChannels::MAX_CHILDREN + 1) { { "path" => ["x"], "snapshot" => "t" } }

    error = assert_raises(Boto::Web::Snapshot::Invalid) { @children.call(SHOW, requested) }

    assert_match(/at most/, error.message)
  end

  private

  def badge(id) = @snapshot.dump(ShopProject::Components::StockBadge.new({ product_id: id }))

  def entry(path, token) = { "path" => path, "snapshot" => token }
end
