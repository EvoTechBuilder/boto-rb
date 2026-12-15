# frozen_string_literal: true

require "test_helper"
require "rack/mock"

class SessionsTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-secret"
  OTHER_SECRET = "another-secret-with-at-least-32-bytes"
  NOW = 1_800_000_000
  OK = [200, {}, ["ok"]].freeze
  PLAIN_APP = ->(_env) { OK }
  READ_APP = lambda do |env|
    [200, { "content-type" => "text/plain" }, [Rack::Request.new(env).session.fetch("user", "none")]]
  end
  CLEAR_APP = lambda do |env|
    Rack::Request.new(env).session.clear
    OK
  end

  def setting_app(value)
    lambda do |env|
      Rack::Request.new(env).session["user"] = value
      OK
    end
  end

  def build(env_name: "production", secret: SECRET, **)
    env = secret ? { "BOTO_SECRET_KEY" => secret } : {}
    Boto::Plugins::Sessions.new(env_name: env_name, env: env, **)
  end

  def clock(time = NOW) = Struct.new(:now).new(Time.at(time))

  def request(plugin, app, cookie: nil)
    env = Rack::MockRequest.env_for("/")
    env["HTTP_COOKIE"] = cookie if cookie
    plugin.call(env, app)
  end

  def set_cookie_of(headers) = Array(headers["set-cookie"]).first

  def cookie_pair(headers) = set_cookie_of(headers).split("; ", 2).first

  def writing(plugin, user = "ana")
    request(plugin, lambda { |env|
      Rack::Request.new(env).session["user"] = user
      OK
    })
  end

  def test_scope_and_plugin_name
    assert_equal :global, Boto::Plugins::Sessions.scope
    assert_equal :sessions, Boto::Plugins::Sessions.plugin_name
  end

  def test_exposes_the_cookie_name_in_the_env_for_the_page_cookies
    env = Rack::MockRequest.env_for("/")
    build(key: "_loja_session").call(env, PLAIN_APP)

    assert_equal "_loja_session", env["boto.session.cookie"]
  end

  def test_round_trip_keeps_the_session_for_the_next_request
    headers = writing(build)[1]

    assert_equal "ana", read_back(build, cookie_pair(headers))
  end

  def test_tampered_cookie_reads_as_an_empty_session
    value = cookie_pair(writing(build)[1]).split("=", 2).last
    tampered = value.dup
    tampered[tampered.length / 2] = tampered[tampered.length / 2] == "A" ? "B" : "A"

    assert_equal "none", read_back(build, "_boto_session=#{tampered}")
  end

  def test_truncated_cookie_reads_as_an_empty_session_not_an_error
    cookie = cookie_pair(writing(build)[1])

    assert_equal "none", read_back(build, cookie[0, 30])
  end

  def test_cookie_from_another_key_reads_as_an_empty_session
    cookie = cookie_pair(writing(build)[1])

    assert_equal "none", read_back(build(secret: OTHER_SECRET), cookie)
  end

  def test_untouched_session_does_not_write_a_cookie
    headers = request(build, PLAIN_APP)[1]

    refute headers.key?("set-cookie")
  end

  def test_untouched_session_with_a_cookie_does_not_rewrite_it
    cookie = cookie_pair(writing(build)[1])
    headers = request(build, READ_APP, cookie: cookie)[1]

    refute headers.key?("set-cookie")
  end

  def test_clear_expires_the_cookie
    cookie = cookie_pair(writing(build)[1])
    headers = request(build, CLEAR_APP, cookie: cookie)[1]

    assert_includes set_cookie_of(headers), "_boto_session=;"
    assert_includes set_cookie_of(headers), "Max-Age=0"
  end

  def test_cookie_attributes
    line = set_cookie_of(writing(build)[1])

    assert_match(/\A_boto_session=[A-Za-z0-9\-_=]+; /, line)
    assert_includes line, "Path=/"
    assert_includes line, "HttpOnly"
    assert_includes line, "SameSite=Lax"
    assert_includes line, "Secure"
    refute_includes line, "Max-Age"
  end

  def test_secure_is_off_in_development_by_default
    line = set_cookie_of(writing(build(env_name: "development"))[1])

    refute_includes line, "Secure"
  end

  def test_secure_can_be_turned_off_in_production
    line = set_cookie_of(writing(build(secure: false))[1])

    refute_includes line, "Secure"
  end

  def test_same_site_option
    line = set_cookie_of(writing(build(same_site: :strict))[1])

    assert_includes line, "SameSite=Strict"
  end

  def test_same_site_none_needs_secure
    error = assert_raises(ArgumentError) { build(same_site: :none, secure: false) }

    assert_includes error.message, "needs secure: true"
    assert_includes set_cookie_of(writing(build(same_site: :none))[1]), "SameSite=None; Secure"
  end

  def test_default_cookie_name_comes_from_the_project_folder
    plugin = Boto::Plugins::Sessions.new(env_name: "production", env: { "BOTO_SECRET_KEY" => SECRET },
                                         project_dir: "/loja/apps/meu-painel")
    line = set_cookie_of(writing(plugin)[1])

    assert_match(/\A_meu_painel_session=/, line)
    assert_equal "ana", read_back(plugin, line.split("; ").first)
  end

  def test_default_cookie_name_without_a_project_folder_is_generic
    assert_match(/\A_boto_session=/, set_cookie_of(writing(build)[1]))
  end

  def test_custom_key_names_the_cookie
    line = set_cookie_of(writing(build(key: "_loja"))[1])

    assert_match(/\A_loja=/, line)
    assert_equal "ana", read_back(build(key: "_loja"), line.split("; ").first)
    assert_equal "none", read_back(build, line.split("; ").first)
  end

  def test_expire_after_sets_max_age_and_expires_the_value_server_side
    time = clock
    plugin = build(expire_after: 60, clock: time)
    headers = request(plugin, setting_app("ana"))[1]
    cookie = cookie_pair(headers)

    assert_includes set_cookie_of(headers), "Max-Age=60"

    time.now = Time.at(NOW + 59)
    assert_equal "ana", read_back(plugin, cookie)

    time.now = Time.at(NOW + 61)
    assert_equal "none", read_back(plugin, cookie)
  end

  def test_development_without_a_key_works_within_the_same_plugin
    plugin = build(env_name: "development", secret: nil)
    cookie = cookie_pair(writing(plugin)[1])

    assert_equal "ana", read_back(plugin, cookie)
    assert_equal "none", read_back(build(env_name: "development", secret: nil), cookie)
  end

  def test_production_without_a_key_fails_at_boot
    error = assert_raises(Boto::Security::SecretKey::Missing) { build(secret: nil) }

    assert_includes error.message,
                    "BOTO_SECRET_KEY (or secret_key in the project's credentials) is required outside development"
  end

  def test_production_takes_the_key_from_the_project_credentials
    credentials = Boto::Credentials.new({ secret_key: SECRET }, project: "painel")
    plugin = build(secret: nil, project_credentials: credentials)
    cookie = cookie_pair(writing(plugin)[1])

    assert_equal "ana", read_back(plugin, cookie)
  end

  def test_session_is_also_reachable_through_request_session
    plugin = build
    seen = nil
    app = lambda do |env|
      seen = Rack::Request.new(env).session.dup
      OK
    end

    cookie = cookie_pair(writing(plugin)[1])
    request(plugin, app, cookie: cookie)

    assert_equal({ "user" => "ana" }, seen)
  end

  def test_session_cookie_is_written_with_the_app_headers_kept
    app = lambda { |env|
      Rack::Request.new(env).session["user"] = "ana"
      [200, { "set-cookie" => "other=1" }, ["ok"]]
    }
    headers = request(build, app)[1]

    assert_equal 2, Array(headers["set-cookie"]).size
    assert_includes Array(headers["set-cookie"]), "other=1"
  end

  def test_session_above_the_cookie_limit_raises
    big = lambda { |env|
      Rack::Request.new(env).session["blob"] = "x" * 5000
      OK
    }

    assert_raises(Boto::Security::SessionCipher::TooLarge) { request(build, big) }
  end

  def test_invalid_options_fail_at_boot
    assert_raises(ArgumentError) { build(key: "bad name") }
    assert_raises(ArgumentError) { build(expire_after: 0) }
    assert_raises(ArgumentError) { build(expire_after: "60") }
    assert_raises(ArgumentError) { build(same_site: :bogus) }
    assert_raises(ArgumentError) { build(secure: "yes") }
    assert_raises(ArgumentError) { build(unknown: true) }
  end

  private

  def read_back(plugin, cookie)
    request(plugin, READ_APP, cookie: cookie)[2].first
  end
end
