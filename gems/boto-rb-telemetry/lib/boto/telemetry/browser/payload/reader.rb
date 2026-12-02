# frozen_string_literal: true

module Boto
  module Telemetry
    module Browser
      class Payload
        # Reads one body. Holds the known operations and the :telemetry filter the texts go through.
        class Reader
          def initialize(operations:, filter:)
            @operations = operations
            @scrubber = Scrubber.new(filter: filter)
          end

          def read(body)
            data = decode(body)
            raise Invalid, "unsupported version" unless data["v"] == VERSION

            Payload.new(route: route(data["route"]), browser: browser(data["browser"]), events: events(data["events"]))
          end

          private

          def decode(body)
            raise Invalid, "body must be a String" unless body.is_a?(String)
            raise Invalid, "body larger than #{MAX_BYTES} bytes" if body.bytesize > MAX_BYTES

            data = JSON.parse(body)
            raise Invalid, "body must be a JSON object" unless data.is_a?(Hash)

            data
          rescue JSON::ParserError
            raise Invalid, "body is not valid JSON"
          end

          # Only the path is kept: the query and the fragment never leave the browser.
          def route(value)
            raise Invalid, "route must be a String" unless value.is_a?(String)

            text(value.split(ROUTE_CUT, 2).first.to_s, MAX_ROUTE_LENGTH, "route")
          end

          def browser(value)
            return OTHER_BROWSER unless value.is_a?(String)

            match = BROWSER_PATTERN.match(value)
            return "#{match[1]} #{match[2].to_i}" if match

            from_user_agent(value)
          end

          def from_user_agent(agent)
            USER_AGENT_PATTERNS.each do |family, pattern|
              match = pattern.match(agent)
              return "#{family} #{match[1].to_i}" if match
            end
            OTHER_BROWSER
          end

          def events(value)
            raise Invalid, "events must be an Array" unless value.is_a?(Array)
            raise Invalid, "more than #{MAX_EVENTS} events" if value.size > MAX_EVENTS

            value.filter_map { |item| event(item) }.freeze
          end

          def event(data)
            raise Invalid, "event must be an object" unless data.is_a?(Hash)

            case data["t"]
            when "vital" then vital_event(data)
            when "call" then call_event(data)
            when "error" then error_event(data)
            when "view" then View.new
            else raise Invalid, "unknown event type"
            end
          rescue Invalid
            nil
          end

          def vital_event(data)
            raise Invalid, "unknown vital" unless VITAL_LIMITS.key?(data["name"])

            Vital.new(name: data["name"], value: within(data["value"], 0..VITAL_LIMITS.fetch(data["name"]), "vital"))
          end

          def call_event(data)
            ref = text(data["ref"], MAX_REF_LENGTH, "ref")
            op = text(data["op"], MAX_OP_LENGTH, "op")
            raise Invalid, "unknown operation" unless @operations.include?("#{ref}.#{op}")

            Call.new(ref: ref, op: op, status: status(data["status"]),
                     ms: within(data["ms"], 0..MAX_MS, "ms"), trace: trace(data["trace"]))
          end

          def error_event(data)
            JsError.new(
              kind: text(data["kind"], MAX_KIND_LENGTH, "kind"),
              message: @scrubber.call(text(data["message"] || "", MAX_MESSAGE_LENGTH, "message", min: 0)),
              source: text(data["source"] || "", MAX_SOURCE_LENGTH, "source", min: 0),
              stack: stack(data["stack"]),
              unhandled: data["unhandled"] == true
            )
          end

          # A broken trace is removed, but the call it belongs to is kept.
          def trace(data)
            return nil unless data.is_a?(Hash)

            Trace.new(id: hex(data["id"], TRACE_ID_PATTERN, "trace id"),
                      span: hex(data["span"], SPAN_ID_PATTERN, "trace span"),
                      start: whole(data["start"]))
          rescue Invalid
            nil
          end

          # Truncates first, so the scrubber only works on the lines that are kept.
          def stack(value)
            return nil if value.nil?
            raise Invalid, "stack must be a String" unless value.is_a?(String)

            @scrubber.call(value.lines.first(MAX_STACK_LINES).join)
          end

          def status(value)
            raise Invalid, "status out of range" unless value.is_a?(Integer) && STATUS_RANGE.cover?(value)

            value
          end

          def within(value, range, name)
            raise Invalid, "#{name} out of range" unless value.is_a?(Numeric) && range.cover?(value)

            value
          end

          def whole(value)
            raise Invalid, "trace start must be an Integer >= 0" unless value.is_a?(Integer) && value >= 0

            value
          end

          def hex(value, pattern, name)
            raise Invalid, "#{name} must be hexadecimal" unless value.is_a?(String) && value.match?(pattern)

            value
          end

          def text(value, max, name, min: 1)
            valid = value.is_a?(String) && value.length.between?(min, max)
            raise Invalid, "#{name} must be a String of #{min} to #{max} characters" unless valid

            value
          end
        end
      end
    end
  end
end
