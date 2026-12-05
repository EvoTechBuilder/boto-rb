# frozen_string_literal: true

require "rack"

module Boto
  module Web
    # Cookies a page writes: queued in the request env, put on the response headers by apply.
    module PageCookies
      module_function

      KEY = "boto.web.cookies"
      # Literal name of the :sessions plugin's env key (the security gem may not be loaded).
      SESSION_COOKIE_ENV = "boto.session.cookie"
      DEFAULTS = { http_only: true, same_site: :lax, path: "/" }.freeze
      SET = :set
      DELETE = :delete

      def set(env, name, value, **options)
        guard!(env, name)
        queue(env) << [SET, name, { value: value.to_s, secure: Rack::Request.new(env).ssl? }.merge(DEFAULTS, options)]
      end

      def delete(env, name, **options)
        guard!(env, name)
        queue(env) << [DELETE, name, DEFAULTS.merge(options)]
      end

      def apply(env, headers)
        queued = env[KEY]
        return headers if queued.nil? || queued.empty?

        queued.each { |action, name, options| write(headers, action, name, options) }
        headers
      end

      def write(headers, action, name, options)
        if action == SET
          Rack::Utils.set_cookie_header!(headers, name, options)
        else
          Rack::Utils.delete_cookie_header!(headers, name, options)
        end
      end

      def queue(env) = env[KEY] ||= []

      # A frozen env is a page built without a request; the session cookie belongs to the plugin.
      def guard!(env, name)
        raise ArgumentError, "set_cookie needs the request (build the page with env:)" if env.frozen?
        raise ArgumentError, "#{name} is the session cookie" if name.to_s == env[SESSION_COOKIE_ENV]
      end
    end
  end
end
