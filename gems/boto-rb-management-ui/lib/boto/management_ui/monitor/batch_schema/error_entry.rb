# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # One error of a batch: its known fields, checked against the limits of the format.
        module ErrorEntry
          extend Checks

          def self.call(item)
            data = stringify(item, "error").slice(*ERROR_KEYS)
            data.merge(
              "fingerprint" => text(data["fingerprint"], "error fingerprint", max: MAX_FINGERPRINT_LENGTH),
              "class" => optional_text(data["class"], "error class", max: MAX_CLASS_LENGTH),
              "message" => optional_text(data["message"], "error message", max: MAX_MESSAGE_LENGTH),
              "location" => optional_text(data["location"], "error location", max: MAX_PATH_LENGTH),
              "verb" => optional_text(data["verb"], "error verb", max: MAX_VERB_LENGTH),
              "route" => optional_text(data["route"], "error route", max: MAX_PATH_LENGTH),
              "count" => count(data["count"], "error count"),
              "first_at" => timestamp(data["first_at"], "error first_at"),
              "last_at" => timestamp(data["last_at"], "error last_at"),
              "backtrace" => backtrace(data["backtrace"]),
              "trace_id" => optional_hex(data["trace_id"], "error trace_id", length: TRACE_ID_LENGTH)
            )
          end

          def self.backtrace(value)
            list(value, "error backtrace", max: MAX_BACKTRACE).map do |line|
              text(line, "error backtrace line", max: MAX_BACKTRACE_LINE)
            end
          end
        end
      end
    end
  end
end
