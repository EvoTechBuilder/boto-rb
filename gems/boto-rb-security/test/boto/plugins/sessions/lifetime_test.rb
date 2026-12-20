# frozen_string_literal: true

require "test_helper"
require "rack/mock"

class SessionsLifetimeTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-secret"
  NOW = 1_800_000_000
  COOKIE = "_boto_session"
  OK = [200, {}, ["ok"]].freeze
  PLAIN_APP = ->(_env) { OK }
  READ_APP = lambda do |env|
    [200, { "content-type" => "text/plain" }, [Rack::Request.new(env).session.fetch("user", "none")]]
  end
  CLEAR_APP = lambda do |env|
    Rack::Request.new(env).session.clear
    OK
  end

  def build(**)
    Boto::Plugins::Sessions.new(env_name: "production", env: { "BOTO_SECRET_KEY" => SECRET }, **)
  end

  def clock(time = NOW) = Struct.new(:now).new(Time.at(time))

  def writer(user = "ana")
    lambda do |env|
      Rack::Request.new(env).session["user"] = user
      OK
    end
  end

  # Returns [env, response], so the issued_at the request ended with can be read from the env.
  def call(plugin, app, cookie: nil)
    env = Rack::MockRequest.env_for("/")
    env["HTTP_COOKIE"] = "#{COOKIE}=#{cookie}" if cookie
    [env, plugin.call(env, app)]
  end

  def cookie_of(response)
    line = cookie_line_of(response)
    line && line.split("; ", 2).first.split("=", 2).last
  end

  def cookie_line_of(response) = Array(response[1]["set-cookie"]).first

  def read_back(plugin, cookie) = call(plugin, READ_APP, cookie: cookie)[1][2].first

  def test_idle_cookie_is_rewritten_only_after_half_its_lifetime
    time = clock
    plugin = build(expire_after: 60, clock: time)
    cookie = cookie_of(call(plugin, writer)[1])

    time.now = Time.at(NOW + 29)
    refute cookie_line_of(call(plugin, READ_APP, cookie: cookie)[1])

    time.now = Time.at(NOW + 30)
    assert cookie_line_of(call(plugin, READ_APP, cookie: cookie)[1])
  end

  def test_idle_session_expires_while_an_active_one_is_kept_alive
    time = clock
    plugin = build(expire_after: 60, clock: time)
    cookie = cookie_of(call(plugin, writer)[1])

    time.now = Time.at(NOW + 30)
    cookie = cookie_of(call(plugin, READ_APP, cookie: cookie)[1])
    time.now = Time.at(NOW + 80)
    assert_equal "ana", read_back(plugin, cookie)

    time.now = Time.at(NOW + 200)
    assert_equal "none", read_back(plugin, cookie)
  end

  def test_max_age_empties_the_session_and_expires_the_cookie
    time = clock
    plugin = build(max_age: 100, clock: time)
    cookie = cookie_of(call(plugin, writer)[1])

    time.now = Time.at(NOW + 101)
    response = call(plugin, READ_APP, cookie: cookie)[1]

    assert_equal "none", response[2].first
    assert_includes cookie_line_of(response), "_boto_session=;"
    assert_includes cookie_line_of(response), "Max-Age=0"
  end

  def test_refreshing_an_idle_cookie_does_not_extend_max_age
    time = clock
    plugin = build(expire_after: 60, max_age: 100, clock: time)
    cookie = cookie_of(call(plugin, writer)[1])

    time.now = Time.at(NOW + 30)
    cookie = cookie_of(call(plugin, READ_APP, cookie: cookie)[1])
    time.now = Time.at(NOW + 60)
    cookie = cookie_of(call(plugin, READ_APP, cookie: cookie)[1])
    time.now = Time.at(NOW + 101)

    assert_equal "none", read_back(plugin, cookie)
  end

  def test_a_session_that_is_only_changed_keeps_its_issued_at
    time = clock
    plugin = build(clock: time)
    cookie = cookie_of(call(plugin, writer)[1])

    time.now = Time.at(NOW + 50)
    env, = call(plugin, lambda { |e|
      Rack::Request.new(e).session["cart"] = [1]
      OK
    }, cookie: cookie)

    assert_equal NOW, Boto::Plugins::Sessions.issued_at(env)
  end

  def test_clear_then_fill_in_the_same_request_gets_a_new_issued_at
    time = clock
    plugin = build(clock: time)
    cookie = cookie_of(call(plugin, writer)[1])

    time.now = Time.at(NOW + 50)
    env, response = call(plugin, lambda { |e|
      session = Rack::Request.new(e).session
      session.clear
      session["user"] = "bia"
      OK
    }, cookie: cookie)

    assert_equal NOW + 50, Boto::Plugins::Sessions.issued_at(env)
    assert_equal "bia", read_back(plugin, cookie_of(response))
  end

  def test_first_write_gets_now_as_issued_at
    env, = call(build(clock: clock(NOW + 5)), writer)

    assert_equal NOW + 5, Boto::Plugins::Sessions.issued_at(env)
  end

  def test_issued_at_is_nil_without_a_session_cookie
    env, = call(build, PLAIN_APP)

    assert_nil Boto::Plugins::Sessions.issued_at(env)
  end

  def test_cookie_without_issued_at_is_rewritten_with_now
    time = clock
    plugin = build(clock: time)
    cipher = Boto::Security::SessionCipher.new(key: plugin_key, name: COOKIE, clock: time)
    legacy = cipher.seal({ "user" => "ana" }, issued_at: nil)

    env, response = call(plugin, READ_APP, cookie: legacy)

    assert_equal NOW, Boto::Plugins::Sessions.issued_at(env)
    assert cookie_line_of(response)
    assert_equal "ana", read_back(plugin, cookie_of(response))
  end

  def test_verify_gets_the_session_and_issued_at
    seen = []
    verify = lambda do |session, issued_at|
      seen << [session, issued_at]
      true
    end
    plugin = build(clock: clock, verify: verify)
    cookie = cookie_of(call(plugin, writer)[1])

    call(plugin, READ_APP, cookie: cookie)

    assert_equal [[{ "user" => "ana" }, NOW]], seen
  end

  def test_verify_false_clears_the_session_before_the_app
    plugin = build(verify: ->(_session, _issued_at) { false })
    cookie = cookie_of(call(plugin, writer)[1])
    response = call(plugin, READ_APP, cookie: cookie)[1]

    assert_equal "none", response[2].first
    assert_includes cookie_line_of(response), "Max-Age=0"
  end

  def test_verify_nil_clears_the_session_too
    plugin = build(verify: ->(_session, _issued_at) {})
    cookie = cookie_of(call(plugin, writer)[1])

    assert_equal "none", call(plugin, READ_APP, cookie: cookie)[1][2].first
  end

  def test_verify_true_keeps_the_session_and_writes_nothing
    plugin = build(verify: ->(_session, _issued_at) { true })
    cookie = cookie_of(call(plugin, writer)[1])

    response = call(plugin, READ_APP, cookie: cookie)[1]

    assert_equal "ana", response[2].first
    refute cookie_line_of(response)
  end

  def test_verify_does_not_run_without_a_session
    calls = 0
    plugin = build(verify: ->(_session, _issued_at) { calls += 1 })

    call(plugin, PLAIN_APP)

    assert_equal 0, calls
  end

  def test_rejected_cookie_with_an_empty_session_is_expired
    response = call(build, PLAIN_APP, cookie: "forged")[1]

    assert_includes cookie_line_of(response), "Max-Age=0"
  end

  def test_invalid_lifetime_options_fail_at_boot
    assert_raises(ArgumentError) { build(max_age: 0) }
    assert_raises(ArgumentError) { build(max_age: -1) }
    assert_raises(ArgumentError) { build(max_age: "100") }
    assert_raises(ArgumentError) { build(verify: 1) }
  end

  def test_pure_lifetime_rules
    lifetime = Boto::Plugins::Sessions::Lifetime
    original = { "user" => "ana" }

    assert_equal 9, lifetime.issued_at_for(original, original, nil, 9)
    assert_equal 9, lifetime.issued_at_for({}, original, 1, 9)
    assert_equal 1, lifetime.issued_at_for(original, { "user" => "ana", "x" => 1 }, 1, 9)
    assert_equal 9, lifetime.issued_at_for(original, { "user" => "bia" }, 1, 9)
    refute lifetime.refresh_due?(nil, 60, NOW)
    refute lifetime.refresh_due?(NOW + 60, nil, NOW)
  end

  private

  def plugin_key = Boto::Security::SecretKey.subkey(:sessions, secret: SECRET)
end
