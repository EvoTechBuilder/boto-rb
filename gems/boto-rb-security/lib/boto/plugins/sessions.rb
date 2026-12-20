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
      # Rack's own name for the session, so request.session returns the same Hash in endpoints and views.
      RACK_SESSION_ENV = "rack.session"
      SET_COOKIE = "set-cookie"
      KEY_PURPOSE = :sessions
      DEFAULT_KEY = "_boto_session"
      SAME_SITE = %i[lax strict none].freeze
      COOKIE_NAME = /\A[!#$%&'*+\-.^_`|~0-9A-Za-z]+\z/
      EXPIRED_MAX_AGE = 0

      def call(env, app)
        session = load_session(env)
        original = JSON.generate(session)
        status, headers, body = app.call(env)
        return [status, headers, body] if JSON.generate(session) == original

        [status, with_session_cookie(headers, session), body]
      end

      private

      # Without a key, development generates one that lasts while this plugin lives (until the process restarts).
      def configure(key: nil, expire_after: nil, same_site: :lax, secure: !development?, clock: Time)
        @cookie_name = validate_name(key || default_key)
        @expire_after = validate_expire_after(expire_after)
        @same_site = validate_same_site(same_site)
        @secure = validate_secure(secure)
        raise ArgumentError, "sessions: same_site: :none needs secure: true" if @same_site == :none && !@secure

        @clock = clock
        @cipher = Boto::Security::SessionCipher.new(key: session_key, name: @cookie_name, clock: clock,
                                                    expire_after: @expire_after)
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

      def load_session(env)
        token = Rack::Request.new(env).cookies[@cookie_name]
        env[COOKIE_NAME_ENV] = @cookie_name
        session, _issued_at = (token && @cipher.unseal(token)) || [{}]
        env[SESSION_ENV] = env[RACK_SESSION_ENV] = session
      end

      def with_session_cookie(headers, session)
        cookie = if session.empty?
                   cookie_line("", EXPIRED_MAX_AGE)
                 else
                   cookie_line(@cipher.seal(session, issued_at: @clock.now.to_i), @expire_after)
                 end
        headers.merge(SET_COOKIE => append_cookie(headers[SET_COOKIE], cookie))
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

      def validate_expire_after(value)
        return value if value.nil? || (value.is_a?(Integer) && value.positive?)

        raise ArgumentError, "sessions: expire_after must be nil or a positive Integer of seconds"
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
