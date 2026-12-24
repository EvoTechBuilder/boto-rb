# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # The jobs of a process that runs them. The batch is untrusted: a bad section is left out, a bad item is
        # dropped and a list over its cap is cut, so one bad entry never costs the rest of the batch.
        module Jobs
          extend Checks

          MAX_COUNTS = 200
          MAX_SLOTS = 20
          MAX_QUEUES = 20
          MAX_ITEMS = 50
          MAX_STEPS = 50
          MAX_JOB_LENGTH = MAX_CLASS_LENGTH
          MAX_QUEUE_LENGTH = 64
          MAX_PROCESS_LENGTH = 128
          MAX_EXPRESSION_LENGTH = 64
          MAX_CODE_LENGTH = 64
          MAX_STATUS_LENGTH = 32
          MAX_STEP_NAME_LENGTH = MAX_CLASS_LENGTH
          MAX_ACTION_RESULTS = 50
          # The largest integer a counter column holds exactly (the float of JSON and of SQLite).
          MAX_COUNTER = 2**53
          KINDS = %w[wait retry].freeze
          COUNTERS = %w[completed failed retried discarded].freeze

          def self.call(value)
            data = keep { stringify(value, "jobs") }
            data && sections(data)
          end

          # Runs the block and turns a bad value into nil: the caller then leaves that part out.
          def self.keep
            yield
          rescue Invalid
            nil
          end

          # Lists are cut to the cap, and an item that does not pass is dropped.
          def self.items(value, max)
            return [] unless value.is_a?(Array)

            value.first(max).filter_map { |item| keep { yield item } }
          end

          def self.counter(value, name)
            count(value, name).then do |checked|
              raise Invalid, "#{name} is too large" if checked > MAX_COUNTER

              checked
            end
          end

          def self.sections(data)
            { "panel_actions" => data["panel_actions"] == true, "takes_actions" => data["takes_actions"] == true,
              "counts" => items(data["counts"], MAX_COUNTS) { |item| count_entry(item) },
              "slots" => items(data["slots"], MAX_SLOTS) { |item| slot_entry(item) },
              "action_results" => items(data["action_results"], MAX_ACTION_RESULTS) { |item| action_result(item) },
              "snapshot" => keep { JobSnapshot.call(data["snapshot"]) } }
          end

          # The project's answer to a request it took: the id of the request and how it ended.
          def self.action_result(item)
            data = stringify(item, "jobs action result")
            id = counter(data["id"], "jobs action result id")
            raise Invalid, "jobs action result id must be positive" unless id.positive?

            status = data["status"]
            raise Invalid, "jobs action result status is unknown" unless JobActions::RESULT_STATUSES.include?(status)

            { "id" => id, "status" => status }
          end

          def self.count_entry(item)
            data = stringify(item, "jobs count")
            { "job" => text(data["job"], "jobs count job", max: MAX_JOB_LENGTH),
              "queue" => text(data["queue"], "jobs count queue", max: MAX_QUEUE_LENGTH) }
              .merge(COUNTERS.to_h { |key| [key, counter(data[key], "jobs count #{key}")] })
              .merge("duration_ms" => number(data["duration_ms"], "jobs count duration_ms"))
          end

          def self.slot_entry(item)
            data = stringify(item, "jobs slot")
            slots = counter(data["slots"], "jobs slot slots")
            busy = counter(data["busy"], "jobs slot busy")
            raise Invalid, "jobs slot busy must not exceed slots" if busy > slots

            { "queue" => text(data["queue"], "jobs slot queue", max: MAX_QUEUE_LENGTH),
              "slots" => slots, "busy" => busy }
          end
        end
      end
    end
  end
end
