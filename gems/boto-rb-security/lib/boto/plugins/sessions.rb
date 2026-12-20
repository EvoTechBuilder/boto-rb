# frozen_string_literal: true

require "json"
require "rack"

module Boto
  module Plugins
    # Keeps a session Hash in a signed and encrypted cookie. The app reads and writes it with request.session.
    class Sessions < Boto::Plugin
      scope :global

      SESSION_ENV = "boto.session"
      # The session cookie's name, so the page cookies can refuse to overwrite it.
      COOKIE_NAME_ENV = "boto.session.cookie"
      # The issued_at of the session: the one the cookie carried, or the one it was rewritten with.
      ISSUED_AT_ENV = "boto.session.issued_at"
      # Rack's own name for the session, so request.session returns the same Hash in endpoints and views.
      RACK_SESSION_ENV = "rack.session"
      SET_COOKIE = "set-cookie"
      KEY_PURPOSE = :sessions
      DEFAULT_KEY = "_boto_session"
      SAME_SITE = %i[lax strict none].freeze
      COOKIE_NAME = /\A[!#$%&'*+\-.^_`|~0-9A-Za-z]+\z/
      EXPIRED_MAX_AGE = 0
      EMPTY_JSON = "{}"

      # The issued_at of the request's session, or nil without a session cookie.
      def self.issued_at(env) = env[ISSUED_AT_ENV]

      def call(env, app)
        token = Rack::Request.new(env).cookies[@cookie_name]
        session, issued_at, expires_at = load_session(env, token)
        before = token ? JSON.generate(session) : EMPTY_JSON
        status, headers, body = app.call(env)
        return [status, headers, body] unless rewrite?(session, before, token, issued_at, expires_at)

        [status, with_session_cookie(env, headers, session, before, issued_at), body]
      end

      private

      # Without a key, development generates one that lasts while this plugin lives (until the process restarts).
      def configure(key: nil, expire_after: nil, max_age: nil, verify: nil, same_site: :lax, secure: !development?,
                    clock: Time)
        @cookie_name = validate_name(key || default_key)
        @expire_after = validate_seconds(:expire_after, expire_after)
        @verify = validate_verify(verify)
        @same_site = validate_same_site(same_site)
        @secure = validate_secure(secure)
        raise ArgumentError, "sessions: same_site: :none needs secure: true" if @same_site == :none && !@secure

        @clock = clock
        @cipher = Boto::Security::SessionCipher.new(key: session_key, name: @cookie_name, clock: clock,
                                                    expire_after: @expire_after,
                                                    max_age: validate_seconds(:max_age, max_age))
      end

      # Cookies do not split by port, so projects sharing a host get their own name: _<project>_session.
      # The project name is its folder (apps/painel -> painel); without a folder, the generic name is used.
      def default_key
        return DEFAULT_KEY if project_dir.nil?

        "_#{File.basename(project_dir).tr('-', '_')}_session"
      end

      def session_key
        secret = Boto::Security::SecretKey.secret(env: env || {}, environment: env_name,
                                                  credentials: project_credentials)
        Boto::Security::SecretKey.subkey(KEY_PURPOSE, secret: secret)
      end

      # A session the verify rejects is cleared before the app runs, so the response expires the cookie.
      def load_session(env, token)
        env[COOKIE_NAME_ENV] = @cookie_name
        session, issued_at, expires_at = (token && @cipher.unseal(token)) || [{}]
        session.clear unless verified?(session, issued_at)
        env[SESSION_ENV] = env[RACK_SESSION_ENV] = session
        env[ISSUED_AT_ENV] = issued_at
        [session, issued_at, expires_at]
      end

      def verified?(session, issued_at)
        return true if @verify.nil? || session.empty?

        @verify.call(session, issued_at)
      end

      # An empty session expires only a cookie the request sent; otherwise a change, a legacy cookie or an idle one.
      def rewrite?(session, before, token, issued_at, expires_at)
        return !token.nil? if session.empty?

        issued_at.nil? || JSON.generate(session) != before ||
          Lifetime.refresh_due?(expires_at, @expire_after, @clock.now.to_i)
      end

      def with_session_cookie(env, headers, session, before, issued_at)
        cookie = session.empty? ? cookie_line("", EXPIRED_MAX_AGE) : sealed_line(env, session, before, issued_at)
        headers.merge(SET_COOKIE => append_cookie(headers[SET_COOKIE], cookie))
      end

      def sealed_line(env, session, before, issued_at)
        issued_at = Lifetime.issued_at_for(JSON.parse(before), session, issued_at, @clock.now.to_i)
        env[ISSUED_AT_ENV] = issued_at
        cookie_line(@cipher.seal(session, issued_at: issued_at), @expire_after)
      end

      def cookie_line(value, max_age)
        attributes = ["#{@cookie_name}=#{value}", "Path=/", "HttpOnly", "SameSite=#{@same_site.to_s.capitalize}"]
        attributes << "Secure" if @secure
        attributes << "Max-Age=#{max_age}" if max_age
        attributes.join("; ")
      end

      def append_cookie(current, cookie)
        current.nil? ? cookie : [*current, cookie]
      end

      def validate_name(key)
        return key if key.is_a?(String) && key.match?(COOKIE_NAME)

        raise ArgumentError, "sessions: key must be a valid cookie name, got #{key.inspect}"
      end

      def validate_seconds(name, value)
        return value if value.nil? || (value.is_a?(Integer) && value.positive?)

        raise ArgumentError, "sessions: #{name} must be nil or a positive Integer of seconds"
      end

      def validate_verify(value)
        return value if value.nil? || value.respond_to?(:call)

        raise ArgumentError, "sessions: verify must respond to call(session, issued_at)"
      end

      def validate_same_site(value)
        return value if SAME_SITE.include?(value)

        raise ArgumentError, "sessions: same_site must be one of #{SAME_SITE.map(&:inspect).join(', ')}"
      end

      def validate_secure(value)
        return value if [true, false].include?(value)

        raise ArgumentError, "sessions: secure must be true or false"
      end
    end
  end
end
