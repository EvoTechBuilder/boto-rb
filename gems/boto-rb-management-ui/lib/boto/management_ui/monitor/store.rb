# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      # Interface of the monitor stores. MemoryStore follows it, and the SQL store will too.
      # #ingest only receives batches already checked by BatchSchema.
      module Store
        DEFAULT_ERROR_SOURCE = "server"

        # Stores a validated batch. received_at is the Time the gateway got it.
        def ingest(batch, received_at:)
          raise NotImplementedError
        end

        # Names of the services with an instance in the window.
        def services
          raise NotImplementedError
        end

        # Hashes with "instance", "started_at", "last_seen", "process", "in_flight", "streams_open" and "runtime" for
        # each instance. "streams_open" is nil when the app has no stream observer.
        def instances(service)
          raise NotImplementedError
        end

        # Per-minute rows in [from, to): "minute", "kind" ("routes", "operations", "page" or "browser_call"), the
        # labels of the kind, and "count", "sum" and "buckets" summed across the instances.
        def series(service:, from:, to:)
          raise NotImplementedError
        end

        # Per-minute rows per route in [from, to): "minute", "route", the counters of the stream series ("opened",
        # "resumed", "events_sent", ...), "rejected" and "closed" by reason, and "duration" (count, sum, buckets).
        def streams(service:, from:, to:)
          raise NotImplementedError
        end

        # One row per process and minute in [from, to): "minute", "instance", "process", "in_flight" and the
        # runtime fields (cpu, memory, memory_limit, cpu_limit, memory_source, gc_count, dropped, pool).
        def runtime_series(service:, from:, to:)
          raise NotImplementedError
        end

        # Errors of the service and source, one per fingerprint, with "count", "first_at" and "last_at". Browser
        # errors also carry "browsers", the count per browser.
        def errors(service, source: DEFAULT_ERROR_SOURCE)
          raise NotImplementedError
        end

        # The last `limit` traces of the service, newest first.
        def traces(service, limit:)
          raise NotImplementedError
        end

        # The kept trace with this id (with its spans), or nil.
        def trace(service, trace_id)
          raise NotImplementedError
        end

        # N+1 groups of the service, one per fingerprint, with "count", "max_repeats", "first_at", "last_at" and "sql".
        def n_plus_ones(service)
          raise NotImplementedError
        end

        # The kept traces with this id in every service (with their spans), each with its "service".
        def traces_by_id(trace_id)
          raise NotImplementedError
        end

        # Last runtime of each instance of the service, as { instance => runtime }.
        def runtime(service)
          raise NotImplementedError
        end

        # Per-minute job counters in [from, to): "minute", "job", "queue", "completed", "failed", "retried",
        # "discarded" and "duration_ms", summed across the batches, replicas and processes of the service.
        def job_counts(service:, from:, to:)
          raise NotImplementedError
        end

        # The slots of the processes of the service seen since `since`: one row per queue, with "queue", "slots" and
        # "busy" summed across those processes.
        def job_slots(service, since:)
          raise NotImplementedError
        end

        # The newest queue snapshot of the service, as a Hash with "at" (a Time) and the snapshot's sections, or nil.
        def job_snapshot(service)
          raise NotImplementedError
        end

        # Whether the last batch of the service that had jobs allows the panel's actions. False without jobs.
        def panel_actions?(service)
          raise NotImplementedError
        end

        # Whether the service has sent a batch with jobs.
        def jobs?(service)
          raise NotImplementedError
        end

        # Opens a retry or delete request for a job, or returns the open one already there (an open request is
        # never doubled). A Hash with "id", "job_id", "action", "user", "status" and "created_at".
        def request_job_action(service, job_id, action, user, now:)
          raise NotImplementedError
        end

        # The requests the agent takes at the batch of the service: up to JobActions::MAX_TAKE live pending ones,
        # oldest first, each moved to sent once. Rows as in #request_job_action. The results of the batch are closed
        # by #ingest, in the same write.
        def take_job_actions(service, now:)
          raise NotImplementedError
        end

        # How many open requests of the service are live at now.
        def open_job_actions(service, now:)
          raise NotImplementedError
        end

        # The newest request of each of the job_ids, as { job_id => row }, with the status at now.
        def latest_job_actions(service, job_ids, now:)
          raise NotImplementedError
        end
      end
    end
  end
end
