# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # Errors by service, keyed by source and fingerprint. Delete and set moves the updated one to the end, so
        # the cap drops the oldest.
        class ErrorTable
          include Staleness

          def initialize(max_errors:)
            @max_errors = max_errors
            @errors = {}
          end

          def add(service, errors, source)
            known = @errors.fetch(service, {})
            errors.each { |error| remember(known, error.merge("source" => source)) }
            @errors[service] = known.to_a.last(@max_errors).to_h
          end

          def get(service, source:)
            @errors.fetch(service, {}).values.select { |error| error["source"] == source }
          end

          def prune(cutoff)
            @errors.each_value { |known| known.delete_if { |_fingerprint, error| stale?(error["last_at"], cutoff) } }
          end

          private

          def remember(known, error)
            key = [error["source"], error["fingerprint"]]
            previous = known.delete(key)
            known[key] = previous ? merge(previous, error) : error
          end

          def merge(previous, error)
            merged = error.merge("count" => previous["count"] + error["count"], "first_at" => previous["first_at"])
            return merged unless error.key?("browsers")

            merged.merge("browsers" => sum_browsers(previous["browsers"], error["browsers"]))
          end

          def sum_browsers(previous, incoming)
            previous.merge(incoming) { |_browser, old, new| old + new }
          end
        end
      end
    end
  end
end
