# frozen_string_literal: true

require "test_helper"
require "support/view_builder"
require "support/dispatch/page"
require "support/dispatch/badge"

# An action on a component of the view's layout goes through the _layout path; a selector the layout does not
# render is refused like any other child that is not there.
class DispatcherLayoutTest < Minitest::Test
  include ViewBuilder

  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: "0123456789abcdef0123456789abcdef-dispatch-layout")
  REGISTRY = Boto::Web::Registry.new(components: [DispatchBadge], views: [DispatchPage])
  LAYOUT = Boto::Web::Layouts::Template.compile(%(<dispatch-badge count="2"></dispatch-badge>), registry: REGISTRY)
  LAYOUTS = Boto::Web::Layouts.new({ application: LAYOUT }, [], REGISTRY)
  PAGE_VALUE = { count: 1, total: 10 }.freeze

  def setup
    @snapshot = Boto::Web::Snapshot.new(key: KEY, ttl: 3600)
    renderer = Boto::Web::Renderer.new(snapshot: @snapshot, registry: REGISTRY)
    @dispatcher = Boto::Web::Dispatcher.new(snapshot: @snapshot, renderer:, registry: REGISTRY, layouts: LAYOUTS)
  end

  def test_an_action_on_a_component_of_the_layout_changes_its_state
    status, body = @dispatcher.call(layout_action("dispatch-badge:0"))

    assert_equal 200, status
    assert_equal 1, @snapshot.load(body["component"]).hits
  end

  def test_a_selector_the_layout_does_not_render_is_refused
    status, body = @dispatcher.call(layout_action("dispatch-other:0"))

    assert_equal [400, "invalid_snapshot"], [status, body["reason"]]
  end

  def layout_action(segment)
    { "v" => 1, "kind" => "action", "view" => @snapshot.dump(build_view(DispatchPage, PAGE_VALUE, id: 1, page: 1)),
      "path" => ["_layout", segment], "component" => @snapshot.dump(DispatchBadge.build(count: 2)),
      "changed" => {}, "action" => "hit", "args" => {} }
  end
end
