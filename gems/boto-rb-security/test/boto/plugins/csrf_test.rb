# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "uri"

class Boto::Plugins::CsrfTest < Minitest::Test
  CSRF = Boto::Plugins::Csrf
  SESSION = Boto::Plugins::Sessions::SESSION_ENV
  OK = [200, {}, ["ok"]].freeze
  PASS_APP = ->(_env) { OK }
  FORM = "application/x-www-form-urlencoded"
  BOUNDARY = "BotoBoundary"
  TOKEN_HEADER = "HTTP_X_CSRF_TOKEN"
  SMALL_LIMIT = 1024

  def test_scope_and_plugin_name
    assert_equal :endpoint, CSRF.scope
    assert_equal :csrf, CSRF.plugin_name
  end

  def test_post_without_token_is_forbidden
    assert_equal 403, status_of(env_for)
  end

  def test_token_from_another_session_is_forbidden
    token = CSRF.token(env_for(method: "GET", session: {}))

    assert_equal 403, status_of(env_for(session: {}, headers: { TOKEN_HEADER => token }))
  end

  def test_token_is_refused_before_the_session_has_one
    other = CSRF.token(env_for(method: "GET", session: {}))

    assert_equal 403, status_of(env_for(session: {}, headers: { TOKEN_HEADER => other }))
  end

  def test_empty_session_refusal_tells_the_browser_to_reload
    status, headers, body = build.call(env_for(session: {}, headers: { TOKEN_HEADER => "x" }), PASS_APP)

    assert_equal 403, status
    assert_equal "session", headers["x-boto-csrf"]
    assert_equal Boto::Problem.response(403, detail: "invalid CSRF token")[2], body
  end

  def test_post_without_token_in_a_session_without_token_reloads
    assert_equal "session", refusal_headers(env_for)["x-boto-csrf"]
  end

  def test_wrong_token_in_a_session_with_a_token_has_no_reload_header
    session = {}
    CSRF.token(env_for(method: "GET", session: session))
    other = CSRF.token(env_for(method: "GET", session: {}))

    refute refusal_headers(env_for(session: session, headers: { TOKEN_HEADER => other })).key?("x-boto-csrf")
  end

  def test_foreign_origin_with_a_valid_token_has_no_reload_header
    session = {}
    token = CSRF.token(env_for(method: "GET", session: session))
    env = env_for(session: session, headers: { TOKEN_HEADER => token, "HTTP_ORIGIN" => "https://evil.example" })

    refute refusal_headers(env).key?("x-boto-csrf")
  end

  def test_two_masks_of_the_same_session_are_different_and_both_pass
    session = {}
    first = CSRF.token(env_for(method: "GET", session: session))
    second = CSRF.token(env_for(method: "GET", session: session))

    refute_equal first, second
    assert_equal 200, status_of(env_for(session: session, headers: { TOKEN_HEADER => first }))
    assert_equal 200, status_of(env_for(session: session, headers: { TOKEN_HEADER => second }))
  end

  def test_token_in_urlencoded_form_field_is_accepted
    session = {}
    token = CSRF.token(env_for(method: "GET", session: session))
    input = URI.encode_www_form(Boto::Plugins::Csrf::FIELD => token)

    assert_equal 200, status_of(env_for(session: session, input: input, headers: { "CONTENT_TYPE" => FORM }))
  end

  def test_token_in_multipart_form_field_is_accepted
    session = {}
    token = CSRF.token(env_for(method: "GET", session: session))
    input = ["--#{BOUNDARY}", %(Content-Disposition: form-data; name="authenticity_token"), "", token,
             "--#{BOUNDARY}--", ""].join("\r\n")
    headers = { "CONTENT_TYPE" => "multipart/form-data; boundary=#{BOUNDARY}" }

    assert_equal 200, status_of(env_for(session: session, input: input, headers: headers))
  end

  def test_a_multipart_body_declared_above_the_upload_limit_is_refused_unread
    input = Object.new.tap { |io| io.define_singleton_method(:read) { |*| flunk "the body was read" } }
    env = env_for(headers: { "CONTENT_TYPE" => "multipart/form-data; boundary=#{BOUNDARY}" })
    env["rack.input"] = input
    env["CONTENT_LENGTH"] = (SMALL_LIMIT + 1).to_s

    assert_raises(Boto::Error::PayloadTooLarge) { status_of(env, small_plugin) }
  end

  def test_a_multipart_body_without_length_stops_at_the_upload_limit
    input = ["--#{BOUNDARY}", %(Content-Disposition: form-data; name="file"; filename="a.bin"), "",
             "x" * (SMALL_LIMIT * 4), "--#{BOUNDARY}--", ""].join("\r\n")
    env = env_for(input: input, headers: { "CONTENT_TYPE" => "multipart/form-data; boundary=#{BOUNDARY}" })
    env.delete("CONTENT_LENGTH")

    assert_raises(Boto::Error::PayloadTooLarge) { status_of(env, small_plugin) }
  end

  def test_an_urlencoded_body_above_the_form_limit_is_refused
    input = "title=#{'x' * Boto::RequestBody::DEFAULT_LIMIT}"

    assert_raises(Boto::Error::PayloadTooLarge) { status_of(env_for(input: input, headers: { "CONTENT_TYPE" => FORM })) }
  end

  def test_safe_methods_pass_without_token
    %w[GET HEAD OPTIONS QUERY].each do |method|
      assert_equal 200, status_of(env_for(method: method)), method
    end
  end

  def test_foreign_origin_is_forbidden_even_with_a_valid_token
    session = {}
    token = CSRF.token(env_for(method: "GET", session: session))
    env = env_for(session: session, headers: { TOKEN_HEADER => token, "HTTP_ORIGIN" => "https://evil.example" })

    assert_equal 403, status_of(env)
  end

  def test_same_origin_with_a_valid_token_passes
    session = {}
    token = CSRF.token(env_for(method: "GET", session: session))
    env = env_for(session: session, headers: { TOKEN_HEADER => token, "HTTP_ORIGIN" => "http://example.org" })

    assert_equal 200, status_of(env)
  end

  def test_foreign_referer_is_forbidden_when_there_is_no_origin
    session = {}
    token = CSRF.token(env_for(method: "GET", session: session))
    env = env_for(session: session, headers: { TOKEN_HEADER => token, "HTTP_REFERER" => "https://evil.example/page" })

    assert_equal 403, status_of(env)
  end

  def test_null_origin_is_forbidden
    session = {}
    token = CSRF.token(env_for(method: "GET", session: session))

    assert_equal 403, status_of(env_for(session: session, headers: { TOKEN_HEADER => token, "HTTP_ORIGIN" => "null" }))
  end

  def test_origin_check_can_be_turned_off
    session = {}
    token = CSRF.token(env_for(method: "GET", session: session))
    env = env_for(session: session, headers: { TOKEN_HEADER => token, "HTTP_ORIGIN" => "https://evil.example" })

    assert_equal 200, status_of(env, build(origin_check: false))
  end

  def test_malformed_tokens_are_forbidden
    ["not base64!", "AAAA", "", "A" * 128].each do |bad|
      assert_equal 403, status_of(env_for(headers: { TOKEN_HEADER => bad })), bad.inspect
    end
  end

  def test_token_is_stored_in_the_session
    session = {}
    CSRF.token(env_for(method: "GET", session: session))

    assert_match(/\A[\w-]+=*\z/, session["_csrf_token"])
  end

  def test_missing_sessions_plugin_raises_a_clear_error
    env = Rack::MockRequest.env_for("/orders", method: "POST")
    error = assert_raises(RuntimeError) { build.call(env, PASS_APP) }

    assert_includes error.message, "plugin.use :sessions"
  end

  def test_unknown_option_raises_on_boot
    assert_raises(ArgumentError) { build(unknown: true) }
  end

  def test_origin_check_must_be_boolean
    error = assert_raises(ArgumentError) { build(origin_check: "no") }

    assert_equal "csrf: origin_check must be true or false", error.message
  end

  private

  def build(**) = CSRF.new(env_name: "test", **)

  def small_plugin = build.tap { it.attach(Struct.new(:upload_max_size).new(SMALL_LIMIT)) }

  def status_of(env, plugin = build) = plugin.call(env, PASS_APP).first

  def refusal_headers(env) = build.call(env, PASS_APP)[1]

  def env_for(method: "POST", session: {}, input: "", headers: {})
    env = Rack::MockRequest.env_for("/orders", { method: method, input: input }.merge(headers))
    env[SESSION] = session
    env
  end
end
