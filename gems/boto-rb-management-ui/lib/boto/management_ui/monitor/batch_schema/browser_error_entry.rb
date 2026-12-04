# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # One error of the browser in a batch: like an error of the service, plus its route and browsers.
        module BrowserErrorEntry
          extend Checks

          def self.call(item)
            data = stringify(item, "browser_error").slice(*BROWSER_ERROR_KEYS)
            data.merge(
              "fingerprint" => text(data["fingerprint"], "browser_error fingerprint", max: MAX_FINGERPRINT_LENGTH),
              "class" => optional_text(data["class"], "browser_error class", max: MAX_CLASS_LENGTH),
              "message" => optional_text(data["message"], "browser_error message", max: MAX_MESSAGE_LENGTH),
              "location" => optional_text(data["location"], "browser_error location", max: MAX_PATH_LENGTH),
              "route" => optional_text(data["route"], "browser_error route", max: MAX_PATH_LENGTH),
              "count" => count(data["count"], "browser_error count"),
              "first_at" => timestamp(data["first_at"], "browser_error first_at"),
              "last_at" => timestamp(data["last_at"], "browser_error last_at"),
              "backtrace" => ErrorEntry.backtrace(data["backtrace"]),
              "browsers" => browsers(data["browsers"])
            )
          end

          # Browser name and version (such as "Chrome 131") to how many errors came from it.
          def self.browsers(value)
            valid = value.is_a?(Hash) && value.size <= MAX_BROWSERS
            raise Invalid, "browser_error browsers must be an object with up to #{MAX_BROWSERS} browsers" unless valid

            value.to_h do |browser, total|
              [text(browser, "browser_error browser", max: MAX_BROWSER_LENGTH),
               count(total, "browser_error browser count")]
            end
          end
        end
      end
    end
  end
end
