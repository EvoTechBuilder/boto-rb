# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # One call of the browser to an operation of another project, checked against the limits of the format.
        module BrowserCallEntry
          extend Checks

          def self.call(item)
            data = stringify(item, "browser_call").slice(*BROWSER_CALL_KEYS)
            data.merge(
              "ref" => text(data["ref"], "browser_call ref", max: MAX_SERVICE_LENGTH),
              "operation" => text(data["operation"], "browser_call operation", max: MAX_PATH_LENGTH),
              "status" => status(data["status"], "browser_call status"),
              "count" => count(data["count"], "browser_call count"),
              "sum" => number(data["sum"], "browser_call sum"),
              "buckets" => Series.buckets(data["buckets"], "browser_call")
            )
          end
        end
      end
    end
  end
end
