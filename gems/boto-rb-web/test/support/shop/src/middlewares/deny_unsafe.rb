# frozen_string_literal: true

module ShopProject
  module Middlewares
    # Fixture: refuses a POST that carries the X-Deny header, so a test shows an action runs through the endpoint's stack.
    class DenyUnsafe < Boto::Middleware
      def call(env)
        raise Boto::Error::Forbidden, "marked posts are denied" if request(env).post? && env["HTTP_X_DENY"]

        call_next(env)
      end
    end
  end
end
