# frozen_string_literal: true

module Boto
  module WebSocket
    # The checks of a socket endpoint that sit outside its plugins and its call: the origin and the token wrap the
    # plugin stack (the :auth reads the token as Authorization). The handshake is checked by the App after the call,
    # so a plain GET on the route gets the call's own answer first. Built once at boot, with the origins of the project.
    class Entrance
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
    end
  end
end
