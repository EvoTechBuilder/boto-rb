# frozen_string_literal: true

require "test_helper"
require "cgi"
require "support/view_builder"
require "support/dispatch/page"
require "support/dispatch/fresh"
require "support/dispatch/panel"
require "support/dispatch/badge"

class DispatcherTest < Minitest::Test
  include ViewBuilder

  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: "0123456789abcdef0123456789abcdef-dispatch")
  TTL = 12 * 3600
  REGISTRY = Boto::Web::Registry.new(components: [DispatchBadge], views: [DispatchPage, DispatchFresh, DispatchPanel])
  # The fixtures are top-level classes, so their labels keep the whole name (dispatch_page).
  LABELS = Boto::Web::RouteLabels.new(registry: REGISTRY, namespace: Object)
  NO_LAYOUTS = Boto::Web::Layouts.new({})
  BUMP = { "by" => 1 }.freeze
  # What the endpoint of DispatchPage answers for id 1: the mount of the view takes it.
  PAGE_VALUE = { count: 1, total: 10 }.freeze

  # Answers the endpoint of a view's refresh with the endpoint's own call, as the App's invoker does.
  class ViewInvoker
    def call(klass, **params) = klass.new.call(**params)

    def commands = Boto::Web::Browser::NO_QUEUED
  end

  def setup
    @snapshot = Boto::Web::Snapshot.new(key: KEY, ttl: TTL)
    @renderer = Boto::Web::Renderer.new(snapshot: @snapshot, registry: REGISTRY)
    @dispatcher = dispatcher
  end

  def dispatcher(registry: REGISTRY, snapshot: @snapshot, route_labels: LABELS)
    Boto::Web::Dispatcher.new(snapshot:, renderer: @renderer, registry:, layouts: NO_LAYOUTS, route_labels:)
  end

  def page_token = @snapshot.dump(build_view(DispatchPage, PAGE_VALUE, id: 1, page: 1))

  def action(name, args: {}, changed: {}, view: page_token)
    { "v" => 1, "kind" => "action", "view" => view, "path" => [], "changed" => changed, "action" => name,
      "args" => args }
  end

  def refresh(view:)
    { "v" => 1, "kind" => "refresh", "view" => view, "path" => [], "changed" => {} }
  end

  def block(id, view: page_token)
    { "v" => 1, "kind" => "block", "view" => view, "path" => [], "changed" => {}, "block" => id }
  end

  def child(kind: "action", view: @snapshot.dump(build_view(DispatchPanel)),
            component: @snapshot.dump(DispatchBadge.build(count: 1)), **extra)
    { "v" => 1, "kind" => kind, "view" => view, "path" => ["dispatch-badge:0"], "component" => component,
      "changed" => {}, "action" => "hit", "args" => {} }.merge(extra.transform_keys(&:to_s))
  end

  def reason(body) = body["reason"]

  def test_an_action_moves_the_state_and_answers_only_what_changed
    status, body = @dispatcher.call(action("bump", args: { "by" => 2 }))

    assert_equal 200, status
    assert_equal({ "count" => 3 }, body["states"])
    assert_equal [{ "name" => "bumped", "data" => { total: 3 } }], body["events"]
  end

  def test_a_browser_change_reaches_the_action_and_is_not_sent_back
    _, body = @dispatcher.call(action("save", changed: { "draft" => "oi" }))

    assert_equal({ "saved" => "OI" }, body["states"])
  end

  def test_an_unknown_action_and_a_common_method_are_refused
    assert_equal "unknown_action", reason(@dispatcher.call(action("nope")).last)
    assert_equal [400, "unknown_action"], @dispatcher.call(action("mount")).then { [it[0], reason(it[1])] }
  end

  def test_an_argument_the_action_does_not_take_is_ignored
    status, body = @dispatcher.call(action("bump", args: BUMP.merge("zzz" => 1)))

    assert_equal 200, status
    assert_equal({ "count" => 2 }, body["states"])
  end

  def test_an_argument_that_does_not_fit_its_type_is_a_422_with_its_path
    status, body = @dispatcher.call(action("bump", args: { "by" => "abc" }))

    assert_equal [422, "invalid_input"], [status, reason(body)]
    assert_equal ["by"], body["errors"].map { it[:path] }
  end

  def test_a_missing_declared_argument_is_a_422
    status, body = @dispatcher.call(action("bump", args: {}))

    assert_equal [422, "invalid_input"], [status, reason(body)]
    assert_equal ["by"], body["errors"].map { it[:path] }
  end

  def test_refresh_runs_the_mount_and_keeps_a_state_the_mount_does_not_assign
    token = @snapshot.dump(build_view(DispatchPage, PAGE_VALUE, states: { note: "rascunho" }, id: 1, page: 1))

    status, body = @dispatcher.call(refresh(view: token), invoker: ViewInvoker.new)

    assert_equal 200, status
    assert_equal 1, body["states"]["count"]
    assert_equal "rascunho", @snapshot.load(body["view"]).note
  end

  def test_a_refresh_defined_in_the_view_replaces_the_mount
    _, body = @dispatcher.call(refresh(view: @snapshot.dump(build_view(DispatchFresh))))

    assert_equal({ "refreshed" => true }, body["states"])
  end

  def test_a_tampered_snapshot_is_an_invalid_snapshot
    token = page_token
    tampered = token[0..-2] + (token[-1] == "A" ? "B" : "A")

    status, body = @dispatcher.call(action("bump", args: BUMP, view: tampered))

    assert_equal [400, "invalid_snapshot"], [status, reason(body)]
  end

  def test_an_expired_snapshot_is_refused
    old = Boto::Web::Snapshot.new(key: KEY, ttl: 60, clock: -> { Time.at(0) })
    late = Boto::Web::Snapshot.new(key: KEY, ttl: 60, clock: -> { Time.at(120) })
    token = old.dump(build_view(DispatchPage, PAGE_VALUE, id: 1, page: 1))

    status, body = dispatcher(snapshot: late).call(action("bump", args: BUMP, view: token))

    assert_equal [400, "expired"], [status, reason(body)]
  end

  def test_a_change_to_a_readonly_state_is_refused
    status, body = @dispatcher.call(action("bump", args: BUMP, changed: { "total" => 5 }))

    assert_equal [400, "invalid_snapshot"], [status, reason(body)]
  end

  def test_a_browser_value_that_the_type_refuses_is_a_422
    status, body = @dispatcher.call(action("bump", args: BUMP, changed: { "count" => "abc" }))

    assert_equal [422, "invalid_input"], [status, reason(body)]
  end

  def test_an_action_on_a_child_uses_its_path_and_its_snapshot
    status, body = @dispatcher.call(child)

    assert_equal 200, status
    assert_equal 1, @snapshot.load(body["component"]).hits
  end

  def test_a_component_that_is_not_a_child_of_the_view_is_refused
    status, body = @dispatcher.call(child.merge("path" => ["dispatch-other:0"]))

    assert_equal [400, "invalid_snapshot"], [status, reason(body)]
  end

  def test_a_snapshot_of_another_class_on_a_child_path_is_refused
    status, body = @dispatcher.call(child(component: page_token))

    assert_equal [400, "invalid_snapshot"], [status, reason(body)]
  end

  def test_a_component_snapshot_is_not_accepted_as_the_view
    status, body = @dispatcher.call(action("hit", view: @snapshot.dump(DispatchBadge.build(count: 1))))

    assert_equal [400, "invalid_snapshot"], [status, reason(body)]
  end

  def test_a_refresh_of_a_child_with_a_new_input_runs_its_refresh
    status, body = @dispatcher.call(child(kind: "refresh", inputs: { "count" => "3" }))

    assert_equal 200, status
    assert_equal({ "total" => 30 }, body["states"])
    assert_equal 3, @snapshot.load(body["component"]).count
  end

  def test_a_refresh_of_a_child_with_an_input_that_does_not_fit_is_a_422
    status, body = @dispatcher.call(child(kind: "refresh", inputs: { "count" => "abc" }))

    assert_equal [422, "invalid_input"], [status, reason(body)]
    assert_equal ["count"], body["errors"].map { it[:path] }
  end

  def test_a_refresh_of_a_child_with_an_input_it_does_not_have_is_a_422
    status, body = @dispatcher.call(child(kind: "refresh", inputs: { "zzz" => "1" }))

    assert_equal [422, "invalid_input"], [status, reason(body)]
  end

  def mount(inputs: { "count" => "3" }, path: ["dispatch-badge:0"], view: @snapshot.dump(build_view(DispatchPanel)))
    { "v" => 1, "kind" => "mount", "view" => view, "path" => path, "changed" => {}, "inputs" => inputs }
  end

  def mounted_token(html) = CGI.unescapeHTML(html[/data-snapshot="([^"]+)"/, 1])

  def test_a_mount_renders_the_child_with_a_snapshot_that_loads_back
    status, body = @dispatcher.call(mount)

    assert_equal [200, "mounted"], [status, body["kind"]]
    assert_includes body["html"], %(data-path="dispatch-badge:0")
    assert_equal 3, @snapshot.load(mounted_token(body["html"]), component: DispatchBadge).count
  end

  def test_a_mount_on_a_path_the_view_does_not_have_is_an_invalid_snapshot
    status, body = @dispatcher.call(mount(path: ["dispatch-other:0"]))

    assert_equal [400, "invalid_snapshot"], [status, reason(body)]
  end

  def test_a_mount_with_an_input_it_does_not_declare_is_a_422
    status, body = @dispatcher.call(mount(inputs: { "count" => "3", "zzz" => "1" }))

    assert_equal [422, "invalid_input"], [status, reason(body)]
    assert_equal ["zzz"], body["errors"].map { it[:path] }
  end

  def test_a_mount_with_an_input_that_does_not_fit_is_a_422
    status, body = @dispatcher.call(mount(inputs: { "count" => "abc" }))

    assert_equal [422, "invalid_input"], [status, reason(body)]
    assert_equal ["count"], body["errors"].map { it[:path] }
  end

  def test_a_mount_without_a_required_input_is_a_422
    status, body = @dispatcher.call(mount(inputs: {}))

    assert_equal [422, "invalid_input"], [status, reason(body)]
    assert_equal [["count", "is missing"]], body["errors"].map { [it[:path], it[:message]] }
  end

  def test_a_mount_with_a_null_required_input_is_a_422
    status, body = @dispatcher.call(mount(inputs: { "count" => nil }))

    assert_equal [422, "invalid_input"], [status, reason(body)]
    assert_equal [["count", "is missing"]], body["errors"].map { [it[:path], it[:message]] }
  end

  def test_a_child_class_outside_the_registry_is_an_invalid_snapshot
    status, body = dispatcher(registry: Boto::Web::Registry.new(views: [DispatchPanel])).call(child)

    assert_equal [400, "invalid_snapshot"], [status, reason(body)]
  end

  def test_a_view_class_outside_the_registry_is_an_invalid_snapshot
    status, body = dispatcher(registry: Boto::Web::Registry.new(components: [DispatchBadge])).call(action("bump",
                                                                                                          args: BUMP))

    assert_equal [400, "invalid_snapshot"], [status, reason(body)]
  end

  def test_a_block_request_answers_only_that_block_html
    status, body = @dispatcher.call(block("b1"))

    assert_equal 200, status
    assert_equal({ "b1" => "2" }, body["blocks"])
  end

  def test_an_unknown_block_is_a_bad_request
    status, body = @dispatcher.call(block("b9"))

    assert_equal [400, "bad_request"], [status, reason(body)]
  end

  def test_an_action_that_moves_a_state_read_by_a_server_block_returns_that_block
    _, body = @dispatcher.call(action("bump", args: BUMP))

    assert_equal "4", body["blocks"]["b1"]
  end

  def test_an_action_that_moves_no_block_dependency_returns_no_block
    _, body = @dispatcher.call(action("save", changed: { "draft" => "x" }))

    assert_equal({}, body["blocks"])
  end

  def test_the_new_snapshots_come_back_and_carry_the_state
    _, body = @dispatcher.call(action("bump", args: BUMP))

    assert_equal 2, @snapshot.load(body["view"]).count
  end

  def test_a_child_component_is_rendered_without_the_request
    status, body = @dispatcher.call(child, env: request_env)

    assert_equal 200, status
    refute_respond_to @snapshot.load(body["component"], component: DispatchBadge), :request
  end

  def test_the_request_does_not_change_the_answer_of_an_action
    _, with_request = @dispatcher.call(action("bump", args: BUMP), env: request_env)
    _, without_request = @dispatcher.call(action("bump", args: BUMP))

    assert_equal without_request["states"], with_request["states"]
  end

  def test_an_action_of_the_page_writes_its_label_on_the_env
    env = {}
    @dispatcher.call(action("bump", args: BUMP), env:)

    assert_equal "/_boto/web/dispatch_page#bump", env["boto.route"]
  end

  def test_an_action_and_a_refresh_of_a_child_write_their_labels
    env = {}
    @dispatcher.call(child, env:)
    assert_equal "/_boto/web/dispatch_badge#hit", env["boto.route"]

    env = {}
    @dispatcher.call(child(kind: "refresh", inputs: { "count" => "3" }), env:)
    assert_equal "/_boto/web/dispatch_badge#refresh", env["boto.route"]
  end

  def test_a_refresh_and_a_block_of_the_page_write_their_labels
    env = {}
    @dispatcher.call(refresh(view: page_token), env:, invoker: ViewInvoker.new)
    assert_equal "/_boto/web/dispatch_page#refresh", env["boto.route"]

    env = {}
    @dispatcher.call(block("b1"), env:)
    assert_equal "/_boto/web/dispatch_page#block", env["boto.route"]
  end

  def test_a_mount_writes_the_label_of_the_child
    env = {}
    @dispatcher.call(mount, env:)

    assert_equal "/_boto/web/dispatch_badge#mount", env["boto.route"]
  end

  def test_a_request_refused_before_its_target_writes_no_label
    token = page_token
    tampered = token[0..-2] + (token[-1] == "A" ? "B" : "A")
    refused = [action("bump", args: BUMP, view: tampered), action("nope"), action("mount"), block("b9"),
               mount(path: ["dispatch-other:0"])]

    refused.each do |envelope|
      env = {}
      @dispatcher.call(envelope, env:)

      assert_nil env["boto.route"], envelope.inspect
    end
  end

  def test_a_frozen_env_is_answered_without_a_label
    status, = @dispatcher.call(action("bump", args: BUMP), env: {}.freeze)

    assert_equal 200, status
  end

  # Not frozen: Rack caches the parsed cookies in the env.
  def request_env = { "HTTP_COOKIE" => "currency=USD" }
end
