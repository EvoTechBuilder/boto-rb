# frozen_string_literal: true

require "rack"

module Boto
  module Web
    # The cookies of one request, as a view or a component sees them: reads the request's cookies and queues the writes
    # in the env (PageCookies). The env stays here, so the view never gets it.
    class RequestCookies
      SESSION_MESSAGE = "%<name>s is the session cookie"

      def initialize(env)
        @env = env
      end

      # The session cookie belongs to the :sessions plugin, so a page reads its own cookies, never that one.
      def [](name)
        raise ArgumentError, format(SESSION_MESSAGE, name:) if name.to_s == @env[PageCookies::SESSION_COOKIE_ENV]

        Rack::Request.new(@env).cookies[name.to_s]
      end

      def set(name, value, **options) = PageCookies.set(@env, name, value, **options)

      def delete(name, **options) = PageCookies.delete(@env, name, **options)

      # A component built with no request (a test, or a mount outside the app): nothing to read, nothing to write.
      class Absent
        NO_REQUEST = "set_cookie needs the request (run it through the app)"

        def [](_name) = nil

        def set(*, **) = raise(ArgumentError, NO_REQUEST)

        def delete(*, **) = raise(ArgumentError, NO_REQUEST)
      end

      NONE = Absent.new.freeze
    end
  end
end
