# frozen_string_literal: true

module Boto
  module WebSocket
    # The client broke the protocol or the limits; the code is the close code to answer with (RFC 6455, 7.4.1).
    class Violation < StandardError
      attr_reader :code

      def initialize(code, message)
        @code = code
        super(message)
      end
    end
  end
end
