# frozen_string_literal: true

require "json"
require "time"

module Boto
  module ManagementUi
    module Monitor
      # Store on a Sequel database (see Schema). Behaves like MemoryStore, but keeps rows until Retention purges them.
      class SqlStore
        include Store

        SECONDS_PER_MINUTE = 60
        # With --processes, gateway workers write together. SQLite takes the write lock up front, so the other
        # worker waits out the busy timeout instead of failing when its read turns into a write; Postgres locks the
        # rows it adds to (FOR UPDATE in the writers).
        SQLITE_WRITE_LOCK = { mode: :immediate }.freeze

        # clock is reserved for the instance expiry of the panel queries (task 9).
        def initialize(database:, clock: Time)
          @database = database
          @clock = clock
        end

        def ingest(batch, received_at:)
          @database.transaction(**write_lock) do
            service = batch["service"]
            minute = minute_of(batch["to"])
            SeriesWriter.new(@database).write(service, minute, batch)
            StreamsWriter.new(@database).write(service, minute, batch["streams"]) if batch["streams"]
            writer = ErrorWriter.new(@database)
            BatchSchema::ERROR_SOURCES.each { |key, source| writer.write(service, batch[key], source) }
            NPlusOneWriter.new(@database).write(service, batch["n_plus_ones"])
            batch["traces"].each { |trace| insert_trace(service, trace, received_at) }
            InstanceWriter.new(@database).write(batch, minute, received_at)
          end
          nil
        end

        def services
          @database[:boto_monitor_instances].distinct.select_map(:service)
        end

        def instances(service)
          runtimes = runtime(service)
          latest_instance_rows(service).map { |row| Rows.instance(row, runtimes[row[:instance]]) }
        end

        def series(service:, from:, to:)
          rows = @database[:boto_monitor_series].where(service: service).where(Sequel[:minute] >= from)
                                               .where(Sequel[:minute] < to).order(:minute).all
          rows.map { |row| Rows.series(row) }
        end

        def streams(service:, from:, to:)
          rows = @database[:boto_monitor_streams].where(service: service).where(Sequel[:minute] >= from)
                                                 .where(Sequel[:minute] < to).order(:minute).all
          Rows.streams(rows)
        end

        def runtime_series(service:, from:, to:)
          rows = @database[:boto_monitor_runtime].where(service: service).where(Sequel[:minute] >= from)
                                                 .where(Sequel[:minute] < to).order(:minute, :id).all
          rows.map { |row| Rows.runtime_series(row) }
        end

        def errors(service, source: DEFAULT_ERROR_SOURCE)
          rows = @database[:boto_monitor_errors].where(service: service, source: source).order(:id).all
          rows.map { |row| Rows.error(row) }
        end

        def n_plus_ones(service)
          @database[:boto_monitor_n_plus_ones].where(service: service).order(:id).all.map { |row| Rows.n_plus_one(row) }
        end

        def traces_by_id(trace_id)
          rows = @database[:boto_monitor_traces].where(trace_id: trace_id).order(:id).all
          rows.map { |row| Rows.trace(row).merge("service" => row[:service]) }
        end

        def trace(service, trace_id)
          row = @database[:boto_monitor_traces].where(service: service, trace_id: trace_id).first
          row && Rows.trace(row)
        end

        def traces(service, limit:)
          rows = @database[:boto_monitor_traces].where(service: service).reverse(:received_at, :id).limit(limit).all
          rows.map { |row| Rows.trace(row) }
        end

        def runtime(service)
          latest_runtime_rows(service).to_h { |row| [row[:instance], Rows.runtime(row)] }
        end

        # Deletes what is older than the given cut-offs. Series and runtime use the metrics one; traces, errors and
        # N+1 groups use the traces one, and errors and N+1 groups count by last_at.
        def purge(before_metrics:, before_traces:)
          @database[:boto_monitor_series].where(Sequel[:minute] < before_metrics).delete
          @database[:boto_monitor_runtime].where(Sequel[:minute] < before_metrics).delete
          @database[:boto_monitor_streams].where(Sequel[:minute] < before_metrics).delete
          @database[:boto_monitor_instances].where(Sequel[:last_seen_at] < before_metrics).delete
          @database[:boto_monitor_traces].where(Sequel[:received_at] < before_traces).delete
          @database[:boto_monitor_errors].where(Sequel[:last_at] < before_traces).delete
          @database[:boto_monitor_n_plus_ones].where(Sequel[:last_at] < before_traces).delete
          nil
        end

        private

        def write_lock = @database.database_type == :sqlite ? SQLITE_WRITE_LOCK : {}

        def insert_trace(service, trace, received_at)
          row = trace.slice(*Rows::TRACE_COLUMNS.map(&:to_s)).transform_keys(&:to_sym)
          @database[:boto_monitor_traces].insert(row.merge(
            service: service, received_at: received_at, started_at: Time.iso8601(trace["started_at"]),
            spans: JSON.generate(trace["spans"])
          ))
        end

        def minute_of(text)
          seconds = Time.iso8601(text).to_i
          Time.at(seconds - (seconds % SECONDS_PER_MINUTE)).utc
        end

        # One row per process; the latest one of each instance name, in the order the names first appeared.
        def latest_instance_rows(service)
          rows = @database[:boto_monitor_instances].where(service: service).order(:id).all
          rows.group_by { |row| row[:instance] }.map { |_name, group| group.max_by { |row| row[:last_seen_at] } }
        end

        def latest_runtime_rows(service)
          latest = @database[:boto_monitor_runtime].where(service: service).group(:instance)
                                                   .select(:instance, Sequel.function(:max, :minute).as(:minute))
          @database[:boto_monitor_runtime].join(latest, %i[instance minute]).where(service: service).order(:id).all
        end
      end
    end
  end
end
