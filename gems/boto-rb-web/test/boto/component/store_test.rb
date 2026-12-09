# frozen_string_literal: true

require "test_helper"
require "rack/mock"

class ComponentStoreTest < Minitest::Test
  ENV_WITH = ->(cookie) { Rack::MockRequest.env_for("/", "HTTP_COOKIE" => cookie) }
  THEME_COOKIE = "boto_component_store_test_theme_theme"
  COUNT_COOKIE = "boto_component_store_test_counter_count"

  class Theme < Boto::Component
    selector "store-test-theme"
    state :theme, String, default: "light", store: :cookie
  end

  class Counter < Boto::Component
    selector "store-test-counter"
    state :count, Integer, default: 0, store: :cookie
    action def bump = self.count += 1
  end

  class Draft < Boto::Component
    selector "store-test-draft"
    state :draft, Integer, default: 0, store: :local
    state :notes, String, default: "", store: :session
  end

  def test_an_unknown_store_is_refused_at_boot
    error = assert_raises(ArgumentError) { Class.new(Boto::Component) { state :x, String, store: :web } }

    assert_includes error.message, "store must be one of local, session, cookie"
  end

  def test_a_cookie_store_takes_only_scalar_types
    error = assert_raises(ArgumentError) { Class.new(Boto::Component) { state :tags, [String], store: :cookie } }

    assert_includes error.message, "a :cookie store takes String, Integer, Float or Boolean"
  end

  def test_a_local_or_session_store_takes_any_type
    Class.new(Boto::Component) { state :tags, [String], default: [], store: :local }
  end

  def test_the_cookie_store_is_read_when_the_instance_is_built
    env = ENV_WITH.call("#{THEME_COOKIE}=dark")

    assert_equal "dark", Theme.build(invoker: invoker(env)).theme
  end

  def test_a_cookie_that_does_not_convert_gives_the_default
    env = ENV_WITH.call("#{COUNT_COOKIE}=many")

    assert_equal 0, Counter.build(invoker: invoker(env)).count
  end

  def test_without_the_cookie_the_default_stays
    assert_equal "light", Theme.build(invoker: invoker(ENV_WITH.call(""))).theme
  end

  def test_a_cookie_state_change_in_an_action_is_written_to_the_response
    env = ENV_WITH.call("")
    counter = Counter.build(invoker: invoker(env))
    counter.bump

    assert_includes set_cookies(env), "#{COUNT_COOKIE}=1"
    assert_includes set_cookies(env), "max-age=31536000"
    refute_includes set_cookies(env), "httponly"
  end

  def test_a_browser_change_of_a_cookie_state_is_written_when_the_snapshot_loads
    env = ENV_WITH.call("")
    token = snapshot.dump(Counter.build)

    snapshot.load(token, changed: { "count" => 5 }, invoker: invoker(env))

    assert_includes set_cookies(env), "#{COUNT_COOKIE}=5"
  end

  def test_a_browser_value_that_does_not_convert_gives_the_default
    token = snapshot.dump(Draft.build(draft: 3)) # the browser's stored value is sent as a changed state
    instance = snapshot.load(token, changed: { "draft" => "lots", "notes" => 9 })

    assert_equal 0, instance.draft
    assert_equal "", instance.notes
  end

  def test_a_local_state_writes_no_cookie
    env = ENV_WITH.call("")
    Draft.build(invoker: invoker(env)).draft = 4

    assert_empty set_cookies(env)
  end

  def test_a_change_with_no_request_stays_in_the_instance
    counter = Counter.build
    counter.bump

    assert_equal 1, counter.count
  end

  private

  def invoker(env) = Boto::Web::EndpointInvoker.new(nil, env)

  def snapshot = Boto::Web::Snapshot.new(key: "k" * 32, ttl: 3600)

  def set_cookies(env) = Array(Boto::Web::PageCookies.apply(env, {})["set-cookie"]).join("\n")
end
