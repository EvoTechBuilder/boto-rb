# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
    module Monitor
      # In-memory Store for development. Keeps only the last window and sums series across instances.
      class MemoryStore
        include Store

        DEFAULT_WINDOW = 3600
        DEFAULT_MAX_TRACES = 500
        DEFAULT_MAX_ERRORS = 200
        SECONDS_PER_MINUTE = 60

        def initialize(window: DEFAULT_WINDOW, max_traces: DEFAULT_MAX_TRACES, max_errors: DEFAULT_MAX_ERRORS,
                       clock: Time)
          @window = window
          @clock = clock
          @mutex = Mutex.new
          @series = SeriesTable.new
          @runtime = RuntimeTable.new
          @streams = StreamTable.new
          @traces = TraceTable.new(max_traces:)
          @errors = ErrorTable.new(max_errors:)
          @n_plus_ones = NPlusOneTable.new
          @instances = InstanceTable.new
          @job_counts = JobCountsTable.new
          @job_slots = JobSlotsTable.new
          @jobs = JobsTable.new
          @job_actions = JobActionsTable.new
        end

        def ingest(batch, received_at:)
          @mutex.synchronize do
            prune(@clock.now)
            service = batch["service"]
            minute = minute_of(batch["to"])
            @series.add(service, minute, batch)
            @runtime.add(service, minute, batch)
            @streams.add(service, minute, batch["streams"]) if batch["streams"]
            add_jobs(batch, minute, received_at) if batch["jobs"]
            @traces.add(service, batch["traces"])
            BatchSchema::ERROR_SOURCES.each { |key, source| @errors.add(service, batch[key], source) }
            @n_plus_ones.add(service, batch["n_plus_ones"])
            @instances.record(service, batch, received_at)
          end
          nil
        end

        def services
          read { @instances.services }
        end

        def instances(service)
          read { @instances.list(service) }
        end

        def series(service:, from:, to:)
          read { @series.rows(service:, from:, to:) }
        end

        def runtime_series(service:, from:, to:)
          read { @runtime.rows(service:, from:, to:) }
        end

        def streams(service:, from:, to:)
          read { @streams.rows(service:, from:, to:) }
        end

        def errors(service, source: DEFAULT_ERROR_SOURCE)
          read { @errors.get(service, source:) }
        end

        def n_plus_ones(service)
          read { @n_plus_ones.get(service) }
        end

        def traces_by_id(trace_id)
          read { @traces.by_id(trace_id) }
        end

        def traces(service, limit:)
          read { @traces.recent(service, limit:) }
        end

        def trace(service, trace_id)
          read { @traces.find(service, trace_id) }
        end

        def runtime(service)
          read { @instances.runtime(service) }
        end

        def job_counts(service:, from:, to:)
          read { @job_counts.rows(service:, from:, to:) }
        end

        def job_slots(service, since:)
          read { @job_slots.rows(service, since) }
        end

        def job_snapshot(service)
          read { @jobs.snapshot(service) }
        end

        def panel_actions?(service)
          read { @jobs.panel_actions(service) }
        end

        def jobs?(service)
          read { @jobs.include?(service) }
        end

        def request_job_action(service, job_id, action, user, now:)
          read { @job_actions.request(service, job_id, action, user, now:) }
        end

        def take_job_actions(service, now:)
          read { @job_actions.take(service, now:) }
        end

        def open_job_actions(service, now:)
          read { @job_actions.open_count(service, now:) }
        end

        def latest_job_actions(service, job_ids, now:)
          read { @job_actions.latest(service, job_ids, now:) }
        end

        private

        def read
          @mutex.synchronize do
            prune(@clock.now)
            yield
          end
        end

        def prune(now)
          cutoff = now - @window
          @series.prune(cutoff)
          @runtime.prune(cutoff)
          @streams.prune(cutoff)
          @traces.prune(cutoff)
          @errors.prune(cutoff)
          @n_plus_ones.prune(cutoff)
          @instances.prune(cutoff)
          @job_counts.prune(cutoff)
          @job_slots.prune(cutoff)
          @jobs.prune(cutoff)
          @job_actions.prune(cutoff)
        end

        def add_jobs(batch, minute, received_at)
          @job_counts.add(batch["service"], minute, batch["jobs"]["counts"])
          @job_slots.add(batch, received_at)
          @jobs.add(batch["service"], batch["jobs"], received_at)
          @job_actions.complete(batch["service"], batch["jobs"]["action_results"], now: received_at)
        end

        def minute_of(time)
          seconds = Time.iso8601(time).to_i
          seconds - (seconds % SECONDS_PER_MINUTE)
        end
      end
    end
  end
end
