# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"

module SecureHeadersShop
end

class SecureHeadersTest < Minitest::Test
  APP = ->(_env) { [200, { "content-type" => "text/plain" }, ["ok"]] }
  HTTPS_URL = "https://api.loja.com/"
  DEFAULT_CSP = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; " \
                "font-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'self'; " \
                "form-action 'self'; object-src 'none'"

  def build(env_name: "production", **options)
    Boto::Plugins::SecureHeaders.new(env_name: env_name, **options)
  end

  def headers_for(plugin, env = Rack::MockRequest.env_for("/"), app: APP)
    plugin.call(env, app)[1]
  end

  def test_scope_and_plugin_name
    assert_equal :global, Boto::Plugins::SecureHeaders.scope
    assert_equal :secure_headers, Boto::Plugins::SecureHeaders.plugin_name
  end

  def test_default_headers
    headers = headers_for(build)

    assert_equal DEFAULT_CSP, headers["content-security-policy"]
    assert_equal "DENY", headers["x-frame-options"]
    assert_equal "nosniff", headers["x-content-type-options"]
    assert_equal "strict-origin-when-cross-origin", headers["referrer-policy"]
    assert_equal "same-origin", headers["cross-origin-opener-policy"]
  end

  def test_default_csp_has_no_eval_and_no_inline_script
    script_src = headers_for(build)["content-security-policy"][/script-src [^;]+/]

    refute_includes script_src, "unsafe-eval"
    refute_includes script_src, "unsafe-inline"
  end

  def test_response_body_and_status_are_untouched
    status, _headers, body = build.call(Rack::MockRequest.env_for("/"), APP)

    assert_equal 200, status
    assert_equal ["ok"], body
  end

  def test_csp_directive_is_merged_over_the_default
    csp = headers_for(build(csp: { "img-src" => ["'self'", "https://cdn.loja.com"] }))["content-security-policy"]

    assert_includes csp, "img-src 'self' https://cdn.loja.com; "
    assert_includes csp, "script-src 'self'; "
  end

  def test_csp_accepts_string_value_and_symbol_keys
    csp = headers_for(build(csp: { script_src: "'self' https://js.loja.com" }))["content-security-policy"]

    assert_includes csp, "script-src 'self' https://js.loja.com; "
  end

  def test_csp_nil_removes_a_directive
    csp = headers_for(build(csp: { "object-src" => nil }))["content-security-policy"]

    refute_includes csp, "object-src"
    assert_includes csp, "base-uri 'self'"
  end

  def test_csp_false_disables_the_header_and_keeps_the_others
    headers = headers_for(build(csp: false))

    refute headers.key?("content-security-policy")
    assert_equal "DENY", headers["x-frame-options"]
  end

  def test_frame_options_and_referrer_policy_can_be_changed_or_disabled
    headers = headers_for(build(frame_options: "SAMEORIGIN", referrer_policy: false))

    assert_equal "SAMEORIGIN", headers["x-frame-options"]
    refute headers.key?("referrer-policy")
  end

  def test_hsts_is_absent_in_development_even_over_https
    headers = headers_for(build(env_name: "development"), Rack::MockRequest.env_for(HTTPS_URL))

    refute headers.key?("strict-transport-security")
  end

  def test_hsts_is_sent_in_production_over_https
    headers = headers_for(build, Rack::MockRequest.env_for(HTTPS_URL))

    assert_equal "max-age=63072000; includeSubDomains", headers["strict-transport-security"]
  end

  def test_hsts_is_sent_when_the_proxy_says_https
    env = Rack::MockRequest.env_for("/", "HTTP_X_FORWARDED_PROTO" => "https")

    assert_equal "max-age=63072000; includeSubDomains", headers_for(build, env)["strict-transport-security"]
  end

  def test_plain_http_request_gets_no_hsts
    headers = headers_for(build, Rack::MockRequest.env_for("http://api.loja.com/"))

    refute headers.key?("strict-transport-security")
  end

  def test_hsts_false_disables_the_header
    env = Rack::MockRequest.env_for(HTTPS_URL)

    refute headers_for(build(hsts: false), env).key?("strict-transport-security")
  end

  def test_hsts_options_build_the_header
    env = Rack::MockRequest.env_for(HTTPS_URL)
    plugin = build(hsts: { max_age: 60, include_subdomains: false, preload: true })

    assert_equal "max-age=60; preload", headers_for(plugin, env)["strict-transport-security"]
  end

  def test_header_already_set_by_the_response_is_kept
    app = ->(_env) { [200, { "x-frame-options" => "SAMEORIGIN" }, ["ok"]] }
    headers = headers_for(build, app: app)

    assert_equal "SAMEORIGIN", headers["x-frame-options"]
    assert_equal "nosniff", headers["x-content-type-options"]
  end

  def test_frozen_response_headers_are_copied_not_mutated
    frozen = { "content-type" => "text/plain" }.freeze
    app = ->(_env) { [200, frozen, ["ok"]] }

    headers = headers_for(build, app: app)

    assert_equal "DENY", headers["x-frame-options"]
    refute frozen.key?("x-frame-options")
  end

  def test_unknown_option_raises_at_boot
    assert_raises(ArgumentError) { build(frame_option: "DENY") }
  end

  def test_invalid_option_values_raise_at_boot
    assert_raises(ArgumentError) { build(csp: "default-src 'self'") }
    assert_raises(ArgumentError) { build(csp: { "script-src" => [] }) }
    assert_raises(ArgumentError) { build(csp: { "script-src" => 1 }) }
    assert_raises(ArgumentError) { build(hsts: { maxage: 60 }) }
    assert_raises(ArgumentError) { build(hsts: { max_age: -1 }) }
    assert_raises(ArgumentError) { build(hsts: { preload: "yes" }) }
    assert_raises(ArgumentError) { build(frame_options: 1) }
  end

  def test_invalid_hsts_is_rejected_in_development_too
    assert_raises(ArgumentError) { build(env_name: "development", hsts: { max_age: "1y" }) }
  end

  def test_unknown_route_in_the_app_gets_the_headers
    config = Boto::Configuration.new(env_name: "production").declare_plugin(:secure_headers)
    app = Boto::App.new(namespace: SecureHeadersShop, plugins: config.plugins, env_name: "production",
                        error_output: StringIO.new)

    response = Rack::MockRequest.new(app).get("/nao-existe")

    assert_equal 404, response.status
    assert_equal "DENY", response.headers["x-frame-options"]
    assert_equal DEFAULT_CSP, response.headers["content-security-policy"]
  end
end
