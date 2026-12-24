# frozen_string_literal: true

module Boto
  module WebSocket
    # Browsers cannot send Authorization on a WebSocket, so the token rides in a subprotocol.
    module SubprotocolToken
      PREFIX = "boto.bearer."
      ENCODED = /\A[A-Za-z0-9_-]+\z/
      PRINTABLE = /\A[\x21-\x7e]+\z/
      HEADER = "HTTP_AUTHORIZATION"
      PROTOCOL_HEADER = "HTTP_SEC_WEBSOCKET_PROTOCOL"

      module_function

      def apply(env)
        return if env.key?(HEADER)

        token = token_from(env[PROTOCOL_HEADER])
        env[HEADER] = "Bearer #{token}" if token
        nil
      end

      # Two tokens offered at once are ambiguous, so both are ignored.
      def token_from(header)
        candidates = header.to_s.split(",").map(&:strip).select { |protocol| protocol.start_with?(PREFIX) }
        return unless candidates.size == 1

        decode(candidates.first.delete_prefix(PREFIX))
      end

      def decode(encoded)
        return unless encoded.match?(ENCODED)

        token = (encoded.tr("-_", "+/") + ("=" * (-encoded.size % 4))).unpack1("m0")
        token if token.match?(PRINTABLE)
      rescue ArgumentError
        nil
      end
    end
  end
end
