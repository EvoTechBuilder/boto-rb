# frozen_string_literal: true

require "rack/media_type"
require "rack/request"

module Boto
  module Telemetry
    module Browser
      # The Rack app of POST <base>_boto/rum. Lets in only same-origin posts of the two content types the beacon uses,
      # limits each client address, and hands the valid batches to the collector. Errors go out as the core's problems.
      class Receiver
        POST = "POST"
        METHOD_KEY = "REQUEST_METHOD"
        CONTENT_TYPE_KEY = "CONTENT_TYPE"
        CONTENT_LENGTH_KEY = "CONTENT_LENGTH"
        RACK_INPUT_KEY = "rack.input"
        ORIGIN_KEY = "HTTP_ORIGIN"
        FETCH_SITE_KEY = "HTTP_SEC_FETCH_SITE"
        SAME_ORIGIN = "same-origin"
        CONTENT_TYPES = %w[text/plain application/json].freeze
        NO_CONTENT = 204

        def initialize(collector:, operations:, filter:, limiter:, client_ip:)
          @collector = collector
          @operations = operations
          @filter = filter
          @limiter = limiter
          @client_ip = client_ip
        end

        def call(env)
          check_request!(env)
          @collector.record(Payload.parse(read_body(env), operations: @operations, filter: @filter))
          [NO_CONTENT, {}, []]
        rescue Boto::Error => e
          e.to_response
        rescue Payload::Invalid => e
          Boto::Error::BadRequest.new(e.message).to_response
        end

        private

        def check_request!(env)
          raise Boto::Error::MethodNotAllowed.new([POST]) unless env[METHOD_KEY] == POST
          raise Boto::Error::Forbidden.new unless same_origin?(env)
          unless CONTENT_TYPES.include?(Rack::MediaType.type(env[CONTENT_TYPE_KEY]))
            raise Boto::Error::UnsupportedMediaType.new
          end

          admit!(env)
        end

        # Same origin when the browser says so, or when Origin is the scheme and host of this request.
        def same_origin?(env)
          env[FETCH_SITE_KEY] == SAME_ORIGIN || env[ORIGIN_KEY] == Rack::Request.new(env).base_url
        end

        # A refused request still counts as dropped, so the monitor shows how much the limit turned away.
        def admit!(env)
          @limiter.check!(@client_ip.call(env))
        rescue Boto::Error::TooManyRequests
          @collector.count_dropped
          raise
        end

        def read_body(env)
          raise Boto::Error::PayloadTooLarge.new if env[CONTENT_LENGTH_KEY].to_i > Payload::MAX_BYTES

          input = env[RACK_INPUT_KEY]
          body = (input&.read(Payload::MAX_BYTES + 1) || String.new).force_encoding(Encoding::UTF_8)
          raise Boto::Error::PayloadTooLarge.new if body.bytesize > Payload::MAX_BYTES

          body
        end
      end
    end
  end
end
