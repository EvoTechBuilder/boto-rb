# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # Server-sent events: the name and the schema of each event an endpoint streams. Exclusive with returns and body.
      module Events
        def events(**schemas)
          raise ArgumentError, EVENTS_DUPLICATE_MESSAGE if @event_schemas
          raise ArgumentError, EVENTS_EMPTY_MESSAGE if schemas.empty?
          raise ArgumentError, EVENTS_CONFLICT_MESSAGE if return_schema || body_schema || @status
          raise ArgumentError, REDIRECTS_CONFLICT_MESSAGE if redirects?
          raise ArgumentError, SOCKET_CONFLICT_MESSAGE if socket?

          declared = schemas.to_h { |name, schema| declare_event(name, schema) }
          raise ArgumentError, EVENT_DUPLICATE_MESSAGE if declared.size != schemas.size

          @event_schemas = declared.freeze
        end

        def events?
          !@event_schemas.nil?
        end

        def event_schemas
          @event_schemas || NO_EVENTS
        end

        private

        def declare_event(name, schema)
          event = event_name(name)
          raise ArgumentError, format(EVENT_SCHEMA_MESSAGE, name: event) unless schema_class?(schema)

          [event, schema]
        end

        def event_name(name)
          symbol = name.is_a?(String) ? name.to_sym : name
          return symbol if valid_event_name?(symbol)

          raise ArgumentError, format(EVENT_NAME_MESSAGE, name: name.inspect)
        end

        def valid_event_name?(symbol)
          return false unless symbol.is_a?(Symbol)

          text = symbol.to_s
          EVENT_NAME.match?(text) && !text.start_with?(EVENT_RESERVED_PREFIX)
        end
      end
    end
  end
end
