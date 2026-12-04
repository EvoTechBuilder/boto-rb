# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # One trace of a batch, with its spans, checked against the limits of the format.
        module TraceEntry
          extend Checks

          def self.call(item)
            data = stringify(item, "trace").slice(*TRACE_KEYS)
            data.merge(
              "trace_id" => hex(data["trace_id"], "trace trace_id", length: TRACE_ID_LENGTH),
              "parent_id" => optional_hex(data["parent_id"], "trace parent_id", length: PARENT_ID_LENGTH),
              "verb" => optional_text(data["verb"], "trace verb", max: MAX_VERB_LENGTH),
              "route" => optional_text(data["route"], "trace route", max: MAX_PATH_LENGTH),
              "path" => optional_text(data["path"], "trace path", max: MAX_PATH_LENGTH),
              "status" => status(data["status"], "trace status"),
              "started_at" => timestamp(data["started_at"], "trace started_at"),
              "duration" => number(data["duration"], "trace duration"),
              "reason" => one_of(data["reason"], "trace reason", REASONS),
              "spans" => spans(data["spans"])
            )
          end

          def self.spans(value)
            list(value, "trace spans", max: MAX_SPANS).map { |item| span(item) }
          end

          def self.span(item)
            data = stringify(item, "span").slice(*SPAN_KEYS)
            data.merge(
              "id" => optional_hex(data["id"], "span id", length: PARENT_ID_LENGTH),
              "kind" => one_of(data["kind"], "span kind", SPAN_KINDS),
              "name" => text(data["name"], "span name", max: MAX_SPAN_NAME_LENGTH),
              "start" => number(data["start"], "span start"),
              "duration" => number(data["duration"], "span duration")
            )
          end
        end
      end
    end
  end
end
