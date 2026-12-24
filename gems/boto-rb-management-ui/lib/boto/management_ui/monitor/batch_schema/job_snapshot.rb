# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # The queue snapshot of the service: what waits, runs, is scheduled and failed. Each section has the real
        # total and up to Jobs::MAX_ITEMS items.
        module JobSnapshot
          extend Checks

          STEP_COUNTERS = %w[read filtered skipped written retries].freeze

          def self.call(value)
            return nil if value.nil?

            data = stringify(value, "jobs snapshot")
            { "at" => timestamp(data["at"], "jobs snapshot at"),
              "queues" => Jobs.items(data["queues"], Jobs::MAX_QUEUES) { |item| queue(item) },
              "running" => section(data["running"], "running") { |item| running(item) },
              "scheduled" => section(data["scheduled"], "scheduled") { |item| scheduled(item) },
              "schedules" => Jobs.items(data["schedules"], Jobs::MAX_ITEMS) { |item| schedule(item) },
              "failed" => section(data["failed"], "failed") { |item| failed(item) },
              "batches" => section(data["batches"], "batches") { |item| batch(item) } }
          end

          def self.section(value, name, &)
            data = stringify(value, "jobs snapshot #{name}")
            { "total" => Jobs.counter(data["total"], "jobs snapshot #{name} total"),
              "items" => Jobs.items(data["items"], Jobs::MAX_ITEMS, &) }
          end

          def self.queue(item)
            data = stringify(item, "jobs snapshot queue")
            { "queue" => queue_name(data, "jobs snapshot queue"),
              "waiting" => Jobs.counter(data["waiting"], "jobs snapshot waiting"),
              "oldest_seconds" => data["oldest_seconds"].nil? ? nil : number(data["oldest_seconds"], "oldest_seconds") }
          end

          def self.running(item)
            data = stringify(item, "jobs snapshot running")
            identity(data, "running").merge(
              "queue" => queue_name(data, "running"), "process" => optional_process(data["process"]),
              "started_at" => timestamp(data["started_at"], "running started_at"),
              "attempt" => Jobs.counter(data["attempt"], "running attempt")
            )
          end

          def self.scheduled(item)
            data = stringify(item, "jobs snapshot scheduled")
            identity(data, "scheduled").merge(
              "queue" => queue_name(data, "scheduled"), "run_at" => timestamp(data["run_at"], "scheduled run_at"),
              "attempt" => Jobs.counter(data["attempt"], "scheduled attempt"),
              "kind" => one_of(data["kind"], "scheduled kind", Jobs::KINDS)
            )
          end

          def self.schedule(item)
            data = stringify(item, "jobs snapshot schedule")
            { "job" => text(data["job"], "schedule job", max: Jobs::MAX_JOB_LENGTH),
              "expression" => text(data["expression"], "schedule expression", max: Jobs::MAX_EXPRESSION_LENGTH),
              "next_at" => optional_timestamp(data["next_at"], "schedule next_at") }
          end

          def self.failed(item)
            data = stringify(item, "jobs snapshot failed")
            identity(data, "failed").merge(
              "queue" => queue_name(data, "failed"), "attempts" => Jobs.counter(data["attempts"], "failed attempts"),
              "finished_at" => timestamp(data["finished_at"], "failed finished_at"),
              "error_class" => optional_text(data["error_class"], "failed error_class", max: MAX_CLASS_LENGTH),
              "error_code" => optional_text(data["error_code"], "failed error_code", max: Jobs::MAX_CODE_LENGTH),
              "error_location" => optional_text(data["error_location"], "failed error_location",
                                                max: MAX_BACKTRACE_LINE),
              "batch" => boolean(data["batch"], "failed batch")
            )
          end

          def self.batch(item)
            data = stringify(item, "jobs snapshot batch")
            identity(data, "batch").merge(
              "status" => text(data["status"], "batch status", max: Jobs::MAX_STATUS_LENGTH),
              "run" => Jobs.counter(data["run"], "batch run"),
              "started_at" => timestamp(data["started_at"], "batch started_at"),
              "finished_at" => optional_timestamp(data["finished_at"], "batch finished_at"),
              "steps" => Jobs.items(data["steps"], Jobs::MAX_STEPS) { |entry| step(entry) }
            )
          end

          def self.step(item)
            data = stringify(item, "jobs snapshot step")
            { "name" => text(data["name"], "step name", max: Jobs::MAX_STEP_NAME_LENGTH),
              "status" => text(data["status"], "step status", max: Jobs::MAX_STATUS_LENGTH) }
              .merge(STEP_COUNTERS.to_h { |key| [key, Jobs.counter(data[key], "step #{key}")] })
              .merge("started_at" => timestamp(data["started_at"], "step started_at"),
                     "finished_at" => optional_timestamp(data["finished_at"], "step finished_at"),
                     "error_class" => optional_text(data["error_class"], "step error_class", max: MAX_CLASS_LENGTH))
          end

          # Params that do not pass leave the item without them: a failed job must not vanish from its list.
          def self.identity(data, name)
            { "id" => Jobs.counter(data["id"], "#{name} id"),
              "job" => text(data["job"], "#{name} job", max: Jobs::MAX_JOB_LENGTH),
              "params" => Jobs.keep { JobParams.call(data["params"]) } || {} }
          end

          def self.queue_name(data, name)
            text(data["queue"], "#{name} queue", max: Jobs::MAX_QUEUE_LENGTH)
          end

          def self.optional_process(value)
            optional_text(value, "running process", max: Jobs::MAX_PROCESS_LENGTH)
          end
        end
      end
    end
  end
end
