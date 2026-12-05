# frozen_string_literal: true

require "test_helper"
require "rack/mock"

class PageCookiesTest < Minitest::Test
  HTTPS = { "HTTPS" => "on" }.freeze

  def request_env(**extra) = Rack::MockRequest.env_for("/", extra)

  def applied(env)
    Boto::Web::PageCookies.apply(env, {})
  end

  def attributes_of(headers) = Array(headers["set-cookie"]).first.downcase.split("; ")

  def test_set_defaults_to_http_only_lax_and_root_path
    env = request_env
    Boto::Web::PageCookies.set(env, "currency", "USD")
    attributes = attributes_of(applied(env))

    assert_equal "currency=usd", attributes.first
    assert_includes attributes, "httponly"
    assert_includes attributes, "samesite=lax"
    assert_includes attributes, "path=/"
  end

  def test_secure_follows_https
    env = request_env(**HTTPS)
    Boto::Web::PageCookies.set(env, "currency", "USD")

    assert_includes attributes_of(applied(env)), "secure"
  end

  def test_no_secure_over_plain_http
    env = request_env
    Boto::Web::PageCookies.set(env, "currency", "USD")

    refute_includes attributes_of(applied(env)), "secure"
  end

  def test_user_options_win_over_defaults
    env = request_env
    Boto::Web::PageCookies.set(env, "currency", "USD", same_site: :strict)

    assert_includes attributes_of(applied(env)), "samesite=strict"
  end

  def test_delete_expires_the_cookie
    env = request_env
    Boto::Web::PageCookies.delete(env, "currency")
    attributes = attributes_of(applied(env))

    assert_equal "currency=", attributes.first
    assert_includes attributes, "max-age=0"
  end

  def test_session_cookie_name_is_refused_for_set_and_delete
    env = request_env
    env["boto.session.cookie"] = "_loja_session"

    assert_raises(ArgumentError) { Boto::Web::PageCookies.set(env, "_loja_session", "x") }
    assert_raises(ArgumentError) { Boto::Web::PageCookies.delete(env, "_loja_session") }
  end

  def test_set_without_request_raises
    error = assert_raises(ArgumentError) { Boto::Web::PageCookies.set({}.freeze, "currency", "USD") }

    assert_equal "set_cookie needs the request (build the page with env:)", error.message
  end

  def test_apply_without_cookies_keeps_the_headers
    headers = { "content-type" => "text/plain" }

    assert_equal({ "content-type" => "text/plain" }, Boto::Web::PageCookies.apply(request_env, headers))
  end
end
