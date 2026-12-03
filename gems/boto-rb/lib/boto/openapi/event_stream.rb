# frozen_string_literal: true

module Boto
  module OpenAPI
    # The documentation of an endpoint that streams server-sent events: its 200 stream, the events by name
    # and the error statuses every stream can answer.
    module EventStream
      CONTENT = "text/event-stream"
      DESCRIPTION = "Server-sent events"
      EXTENSION = "x-boto-events"
      STATUS = 200
      ERROR_CODES = [TOO_MANY_REQUESTS, SERVICE_UNAVAILABLE].freeze

      def self.response(event_schemas)
        one_of = event_schemas.values.map(&:json_schema_ref)
        { "description" => DESCRIPTION, "content" => { CONTENT => { "schema" => { "oneOf" => one_of } } } }
      end

      def self.refs(event_schemas)
        event_schemas.to_h { |name, schema| [name.to_s, schema.json_schema_ref] }
      end
    end
  end
end
