# frozen_string_literal: true

module Boto
  module WebSocket
    # The checks of a socket endpoint that sit outside its plugins and its call. The origin and the token wrap the
    # plugin stack (the :auth reads the token as Authorization); the handshake joins the guard, after rate_limit and
    # authorize. Built once at boot, with the origins of the project.
    class Entrance
      # The guard's interface (check!(env, args)), so EndpointRunner calls it the same way for both.
      Gate = Data.define(:guard) do
        def check!(env, args)
          guard&.check!(env, args)
          Handshake.check!(env)
        end
      end

      def initialize(origins)
        @origin_check = OriginCheck.new(origins)
      end

      def wrap_handler(inner)
        lambda do |env|
          @origin_check.check!(env)
          SubprotocolToken.apply(env)
          inner.call(env)
        end
      end

      def wrap_guard(guard) = Gate.new(guard)
    end
  end
end
