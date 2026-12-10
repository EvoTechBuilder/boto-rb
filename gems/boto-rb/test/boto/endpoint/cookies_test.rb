# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "json"
require "stringio"

module EndpointCookieShop
  class Refresh < Boto::Endpoint
    post "/auth/refresh"
    cookie :refresh_token
    sets_cookie :refresh_token, path: "/auth", same_site: :strict

    def call
      token = get_cookie(:refresh_token) or unauthorized
      set_cookie :refresh_token, "#{token}-next", max_age: 60
      { token: token }
    end
  end

  class Revoke < Boto::Endpoint
    post "/auth/revoke"
    cookie :refresh_token
    sets_cookie :refresh_token, path: "/auth", same_site: :strict

    def call
      delete_cookie :refresh_token
      unauthorized
    end
  end

  class Visit < Boto::Endpoint
    post "/visit"
    sets_cookie :visit

    def call
      set_cookie :visit, "v"
      { ok: true }
    end
  end

  class Login < Boto::Endpoint
    post "/login"
    redirects
    sets_cookie :session_token

    def call
      set_cookie :session_token, "abc"
      redirect_to "/board"
    end
  end

  class Plain < Boto::Endpoint
    get "/plain"

    def call = { ok: true }
  end
end

module Boto
  class EndpointCookiesTest < Minitest::Test
    POLICY_KEY = Boto::Endpoint::Cookies::POLICY_KEY
    SESSION_ENV = Boto::Endpoint::Cookies::SESSION_COOKIE_ENV

    def test_defaults_are_http_only_lax_root_path_and_secure_outside_development
      klass = Class.new(Boto::Endpoint) { sets_cookie :refresh_token }

      attributes = written_attributes(klass) { |endpoint| endpoint.send(:set_cookie, :refresh_token, "v") }

      assert_includes attributes, "path=/"
      assert_includes attributes, "httponly"
      assert_includes attributes, "samesite=lax"
      assert_includes attributes, "secure"
    end

    def test_declared_options_reach_the_header
      klass = Class.new(Boto::Endpoint) do
        sets_cookie :refresh_token, path: "/auth", domain: "tickets.test", same_site: :strict, http_only: false,
                                    secure: true
      end

      attributes = written_attributes(klass) { |endpoint| endpoint.send(:set_cookie, :refresh_token, "v") }

      assert_includes attributes, "path=/auth"
      assert_includes attributes, "domain=tickets.test"
      assert_includes attributes, "samesite=strict"
      assert_includes attributes, "secure"
      refute_includes attributes, "httponly"
    end

    def test_secure_follows_the_environment_and_forwarded_proto
      klass = Class.new(Boto::Endpoint) { sets_cookie :refresh_token }
      write = ->(endpoint) { endpoint.send(:set_cookie, :refresh_token, "v") }

      refute_includes written_attributes(klass, env_name: "development", &write), "secure"
      assert_includes written_attributes(klass, env_name: "development", headers: forwarded_https, &write), "secure"
      assert_includes written_attributes(klass, env_name: "production", &write), "secure"
    end

    def test_call_options_merge_over_the_declared_ones
      klass = Class.new(Boto::Endpoint) { sets_cookie :refresh_token, path: "/auth" }

      attributes = written_attributes(klass) do |endpoint|
        endpoint.send(:set_cookie, :refresh_token, "v", max_age: 60)
      end

      assert_includes attributes, "path=/auth"
      assert_includes attributes, "max-age=60"
    end

    def test_expires_option_reaches_the_header
      klass = Class.new(Boto::Endpoint) { sets_cookie :refresh_token }

      attributes = written_attributes(klass) do |endpoint|
        endpoint.send(:set_cookie, :refresh_token, "v", expires: Time.utc(2030))
      end

      assert(attributes.any? { |attribute| attribute.start_with?("expires=") })
    end

    def test_delete_cookie_expires_with_the_declared_path_and_domain
      klass = Class.new(Boto::Endpoint) { sets_cookie :refresh_token, path: "/auth", domain: "tickets.test" }

      attributes = written_attributes(klass) { |endpoint| endpoint.send(:delete_cookie, :refresh_token) }

      assert_includes attributes, "path=/auth"
      assert_includes attributes, "domain=tickets.test"
      assert_includes attributes, "max-age=0"
    end

    def test_session_cookie_name_is_refused
      klass = Class.new(Boto::Endpoint) do
        cookie :_tickets_session
        sets_cookie :_tickets_session
      end
      endpoint = endpoint_for(klass)
      endpoint.env[SESSION_ENV] = "_tickets_session"

      assert_raises(ArgumentError) { endpoint.send(:set_cookie, :_tickets_session, "v") }
      assert_raises(ArgumentError) { endpoint.send(:delete_cookie, :_tickets_session) }
    end

    def test_undeclared_cookie_raises_in_development_and_test_naming_the_missing_line
      %w[development test].each do |env_name|
        endpoint = endpoint_for(Class.new(Boto::Endpoint), env_name: env_name)

        assert_match(/add `cookie :x`/, assert_raises(ArgumentError) { endpoint.send(:get_cookie, :x) }.message)
        assert_match(/add `sets_cookie :x`/,
                     assert_raises(ArgumentError) { endpoint.send(:set_cookie, :x, "v") }.message)
        assert_match(/add `sets_cookie :x`/,
                     assert_raises(ArgumentError) { endpoint.send(:delete_cookie, :x) }.message)
      end
    end

    def test_undeclared_cookie_is_allowed_in_production_with_the_defaults
      klass = Class.new(Boto::Endpoint)
      endpoint = endpoint_for(klass, env_name: "production", headers: { "HTTP_COOKIE" => "x=1" })

      assert_equal "1", endpoint.send(:get_cookie, :x)
      attributes = written_attributes(klass) { |e| e.send(:set_cookie, :x, "v") }
      assert_includes attributes, "path=/"
      assert_includes written_attributes(klass) { |e| e.send(:delete_cookie, :x) }, "max-age=0"
    end

    def test_get_cookie_reads_the_request_and_is_nil_when_missing
      klass = Class.new(Boto::Endpoint) { cookie :refresh_token }

      assert_equal "abc", endpoint_for(klass, headers: { "HTTP_COOKIE" => "refresh_token=abc" })
                                    .send(:get_cookie, "refresh_token")
      assert_nil endpoint_for(klass).send(:get_cookie, :refresh_token)
    end

    def test_endpoint_built_without_the_policy_key_is_treated_as_test
      endpoint = Class.new(Boto::Endpoint).new(Rack::MockRequest.env_for("/"))

      assert_raises(ArgumentError) { endpoint.send(:get_cookie, :x) }
    end

    def test_cookie_round_trip_through_the_rack_stack
      rack = Rack::MockRequest.new(app_for(EndpointCookieShop))

      first = rack.post("/auth/refresh", "HTTP_COOKIE" => "refresh_token=abc")
      assert_equal({ "token" => "abc" }, JSON.parse(first.body))

      second = rack.post("/auth/refresh", "HTTP_COOKIE" => cookie_pair(first))
      assert_equal({ "token" => "abc-next" }, JSON.parse(second.body))
    end

    def test_failed_call_still_answers_the_queued_delete
      response = Rack::MockRequest.new(app_for(EndpointCookieShop)).post("/auth/revoke",
                                                                          "HTTP_COOKIE" => "refresh_token=abc")

      assert_equal 401, response.status
      assert_includes attributes_of(response), "max-age=0"
      assert_includes attributes_of(response), "path=/auth"
    end

    def test_script_name_prefixes_the_declared_path_through_the_rack_stack
      rack = Rack::MockRequest.new(app_for(EndpointCookieShop))

      response = rack.post("/auth/refresh", "SCRIPT_NAME" => "/tickets", "HTTP_COOKIE" => "refresh_token=abc")

      assert_includes attributes_of(response), "path=/tickets/auth"
    end

    def test_empty_script_name_keeps_the_declared_path
      rack = Rack::MockRequest.new(app_for(EndpointCookieShop))

      with_empty = rack.post("/auth/refresh", "SCRIPT_NAME" => "", "HTTP_COOKIE" => "refresh_token=abc")
      without = rack.post("/auth/refresh", "HTTP_COOKIE" => "refresh_token=abc")

      assert_includes attributes_of(with_empty), "path=/auth"
      assert_includes attributes_of(without), "path=/auth"
    end

    def test_script_name_prefixes_the_default_root_path
      klass = Class.new(Boto::Endpoint) { sets_cookie :visit }

      attributes = written_attributes(klass, headers: { "SCRIPT_NAME" => "/tickets" }) do |endpoint|
        endpoint.send(:set_cookie, :visit, "v")
      end

      assert_includes attributes, "path=/tickets/"
    end

    def test_script_name_prefixes_the_path_of_a_deleted_cookie
      rack = Rack::MockRequest.new(app_for(EndpointCookieShop))

      response = rack.post("/auth/revoke", "SCRIPT_NAME" => "/tickets", "HTTP_COOKIE" => "refresh_token=abc")

      assert_includes attributes_of(response), "path=/tickets/auth"
      assert_includes attributes_of(response), "max-age=0"
    end

    def test_script_name_prefixes_the_location_and_the_cookie_path_of_a_redirect
      response = Rack::MockRequest.new(app_for(EndpointCookieShop)).post("/login", "SCRIPT_NAME" => "/tickets")

      assert_equal 303, response.status
      assert_equal "/tickets/board", response.headers["location"]
      assert_includes attributes_of(response), "path=/tickets/"
    end

    def test_queued_cookie_options_are_not_changed_by_the_prefix
      endpoint = endpoint_for(EndpointCookieShop::Visit, headers: { "SCRIPT_NAME" => "/tickets" })
      endpoint.send(:set_cookie, :visit, "v")

      Boto::Endpoint::Cookies.apply(endpoint.env, {})

      assert_equal "/", endpoint.env[Boto::Endpoint::Cookies::KEY].first[2][:path]
    end

    def test_unauthorized_without_cookie_writes_no_set_cookie
      response = Rack::MockRequest.new(app_for(EndpointCookieShop)).post("/auth/refresh")

      assert_equal 401, response.status
      assert_nil response.headers["set-cookie"]
    end

    def test_endpoint_without_cookies_leaves_the_response_and_env_alone
      app = app_for(EndpointCookieShop)
      env = Rack::MockRequest.env_for("/plain")

      status, headers, = app.call(env)

      assert_equal 200, status
      refute headers.key?("set-cookie")
      refute env.key?(POLICY_KEY)
      refute env.key?(Boto::Endpoint::Cookies::KEY)
    end

    def test_cookie_endpoint_receives_the_policy_in_env
      env = Rack::MockRequest.env_for("/auth/refresh", method: "POST", "HTTP_COOKIE" => "refresh_token=abc")

      app_for(EndpointCookieShop).call(env)

      assert_instance_of Boto::Endpoint::Cookies::Policy, env[POLICY_KEY]
      assert_equal "production", env[POLICY_KEY].env_name
    end

    private

    def endpoint_for(klass, env_name: "test", headers: {})
      env = Rack::MockRequest.env_for("/", headers)
      env[POLICY_KEY] = Boto::Endpoint::Cookies::Policy.new(env_name: env_name)
      klass.new(env)
    end

    def forwarded_https = { "HTTP_X_FORWARDED_PROTO" => "https" }

    def written_attributes(klass, env_name: "production", headers: {})
      endpoint = endpoint_for(klass, env_name: env_name, headers: headers)
      yield endpoint
      header_attributes(Boto::Endpoint::Cookies.apply(endpoint.env, {}))
    end

    def attributes_of(response)
      header_attributes(response.headers)
    end

    def header_attributes(headers)
      Array(headers["set-cookie"]).first.split("; ").map(&:downcase)
    end

    def cookie_pair(response)
      Array(response.headers["set-cookie"]).first.split("; ").first
    end

    def app_for(namespace)
      App.new(namespace: namespace, env_name: "production", error_output: StringIO.new)
    end
  end
end
