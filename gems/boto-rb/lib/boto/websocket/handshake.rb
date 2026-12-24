# frozen_string_literal: true

require "protocol/websocket/headers"

module Boto
  module WebSocket
    # Checks the RFC 6455 opening handshake on a Rack 3 env and builds the 101 response headers.
    module Handshake
      PROTOCOL = "websocket"
      VERSION = "13"
      SUBPROTOCOL = "boto.v1"
      KEY_BYTES = 16

      module_function

      def check!(env)
        raise Error::UpgradeRequired unless upgrade?(env)
        raise Error::BadRequest, "invalid Sec-WebSocket-Key" unless valid_key?(env["HTTP_SEC_WEBSOCKET_KEY"])

        nil
      end

      def headers(env)
        headers = {
          "rack.protocol" => PROTOCOL,
          "sec-websocket-accept" => Protocol::WebSocket::Headers::Nounce.accept_digest(env["HTTP_SEC_WEBSOCKET_KEY"])
        }
        headers["sec-websocket-protocol"] = SUBPROTOCOL if offers_subprotocol?(env)
        headers
      end

      def upgrade?(env)
        env["REQUEST_METHOD"] == "GET" &&
          websocket_protocol?(env["rack.protocol"]) &&
          env["HTTP_SEC_WEBSOCKET_VERSION"] == VERSION
      end

      def websocket_protocol?(protocols)
        protocols.is_a?(Array) && protocols.any? { |protocol| protocol.to_s.casecmp?(PROTOCOL) }
      end

      # Strict base64 (no whitespace, no missing padding) of exactly 16 bytes.
      def valid_key?(key)
        key.is_a?(String) && key.unpack1("m0").bytesize == KEY_BYTES
      rescue ArgumentError
        false
      end

      # Answering a subprotocol the client did not offer makes browsers drop the connection.
      def offers_subprotocol?(env)
        env["HTTP_SEC_WEBSOCKET_PROTOCOL"].to_s.split(",").any? { |protocol| protocol.strip == SUBPROTOCOL }
      end
    end
  end
end
