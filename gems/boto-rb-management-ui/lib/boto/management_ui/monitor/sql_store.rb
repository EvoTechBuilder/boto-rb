# frozen_string_literal: true

require "json"
require "time"

module Boto
  module ManagementUi
    module Monitor
      # Store on an Orm pool (see Schema). Behaves like MemoryStore, but keeps rows until Retention purges them.
      class SqlStore
        include Store

        SECONDS_PER_MINUTE = 60
        INSTANCES = :boto_monitor_instances
        RUNTIME = :boto_monitor_runtime

        # clock is reserved for the instance expiry of the panel queries (task 9).
        def initialize(database:, clock: Time)
          @database = database
          @clock = clock
          @reader = Reader.new(database)
          @statements = Statements.new(database)
          @services_sql = distinct_services_sql
          @latest_runtime_sql = latest_runtime_sql
          @jobs = JobReader.new(database, @reader)
          @job_actions = JobActionWriter.new(@reader, @statements)
          @job_action_reads = JobActionReader.new(@reader)
        end

        def ingest(batch, received_at:)
          @database.transaction { write_batch(batch, received_at) }
          nil
        end

        def services
          @database.select(@services_sql).map(&:first)
        end

        def instances(service)
          runtimes = runtime(service)
          latest_instance_rows(service).map { |row| Rows.instance(row, runtimes[row[:instance]]) }
        end

        def series(service:, from:, to:)
          @reader.all(in_range(:boto_monitor_series, service, from, to).order(:minute)).map { Rows.series(it) }
        end

        def streams(service:, from:, to:)
          Rows.streams(@reader.all(in_range(:boto_monitor_streams, service, from, to).order(:minute)))
        end

        def runtime_series(service:, from:, to:)
          query = in_range(RUNTIME, service, from, to).order(:minute, :id)
          @reader.all(query).map { Rows.runtime_series(it) }
        end

        def errors(service, source: DEFAULT_ERROR_SOURCE)
          @reader.all(@reader.query(:boto_monitor_errors).where(service: service, source: source).order(:id))
                 .map { Rows.error(it) }
        end

        def n_plus_ones(service)
          rows = @reader.all(@reader.query(:boto_monitor_n_plus_ones).where(service: service).order(:id))
          rows.map { Rows.n_plus_one(it) }
        end

        def traces_by_id(trace_id)
          rows = @reader.all(@reader.query(:boto_monitor_traces).where(trace_id: trace_id).order(:id))
          rows.map { |row| Rows.trace(row).merge("service" => row[:service]) }
        end

        def trace(service, trace_id)
          row = @reader.first(@reader.query(:boto_monitor_traces).where(service: service, trace_id: trace_id))
          row && Rows.trace(row)
        end

        def traces(service, limit:)
          query = @reader.query(:boto_monitor_traces).where(service: service)
          rows = @reader.all(query.order(query[:received_at].desc, query[:id].desc).limit(limit))
          rows.map { |row| Rows.trace(row) }
        end

        def runtime(service)
          latest_runtime_rows(service).to_h { |row| [row[:instance], Rows.runtime(row)] }
        end

        def job_counts(service:, from:, to:)
          @jobs.counts(service, from, to)
        end

        def job_slots(service, since:)
          @jobs.slots(service, since)
        end

        def job_snapshot(service)
          @jobs.snapshot(service)
        end

        def panel_actions?(service)
          @jobs.panel_actions?(service)
        end

        def jobs?(service)
          @jobs.jobs?(service)
        end

        def request_job_action(service, job_id, action, user, now:)
          @job_actions.request(service, job_id, action, user, now)
        end

        def take_job_actions(service, now:)
          @job_actions.take(service, now)
        end

        def open_job_actions(service, now:)
          @job_action_reads.open_count(service, now)
        end

        def latest_job_actions(service, job_ids, now:)
          @job_action_reads.latest(service, job_ids, now)
        end

        # Deletes what is older than the given cut-offs. Series and runtime use the metrics one; traces, errors and
        # N+1 groups use the traces one, and errors and N+1 groups count by last_at.
        def purge(before_metrics:, before_traces:)
          purge_older(:boto_monitor_series, :minute, before_metrics)
          purge_older(RUNTIME, :minute, before_metrics)
          purge_older(:boto_monitor_streams, :minute, before_metrics)
          purge_older(:boto_monitor_job_counts, :minute, before_metrics)
          purge_older(:boto_monitor_job_actions, :created_at, before_metrics)
          purge_older(:boto_monitor_job_slots, :last_seen_at, before_metrics)
          purge_older(:boto_monitor_jobs, :seen_at, before_metrics)
          purge_older(INSTANCES, :last_seen_at, before_metrics)
          purge_older(:boto_monitor_traces, :received_at, before_traces)
          purge_older(:boto_monitor_errors, :last_at, before_traces)
          purge_older(:boto_monitor_n_plus_ones, :last_at, before_traces)
          nil
        end

        private

        def write_batch(batch, received_at)
          service = batch["service"]
          minute = minute_of(batch["to"])
          SeriesWriter.new(@reader, @statements).write(service, minute, batch)
          StreamsWriter.new(@reader, @statements).write(service, minute, batch["streams"]) if batch["streams"]
          JobsWriter.new(@reader, @statements).write(batch, minute, received_at) if batch["jobs"]
          @job_actions.complete(service, batch["jobs"]["action_results"], received_at) if batch["jobs"]
          writer = ErrorWriter.new(@reader, @statements)
          BatchSchema::ERROR_SOURCES.each { |key, source| writer.write(service, batch[key], source) }
          NPlusOneWriter.new(@reader, @statements).write(service, batch["n_plus_ones"])
          batch["traces"].each { |trace| insert_trace(service, trace, received_at) }
          InstanceWriter.new(@statements).write(batch, minute, received_at)
        end

        def insert_trace(service, trace, received_at)
          row = trace.slice(*Rows::TRACE_COLUMNS.map(&:to_s)).transform_keys(&:to_sym)
          @statements.insert(:boto_monitor_traces, row.merge(
                                                     service: service, received_at: received_at, started_at: Time.iso8601(trace["started_at"]),
                                                     spans: JSON.generate(trace["spans"])
                                                   ))
        end

        def in_range(table, service, from, to)
          query = @reader.query(table).where(service: service)
          minute = query[:minute]
          query.where(minute >= from).where(minute < to)
        end

        def purge_older(table, column, cut_off)
          query = @reader.query(table)
          query.where(query[column] < cut_off).delete
        end

        def minute_of(text)
          seconds = Time.iso8601(text).to_i
          Time.at(seconds - (seconds % SECONDS_PER_MINUTE)).utc
        end

        # One row per process; the latest one of each instance name, in the order the names first appeared.
        def latest_instance_rows(service)
          rows = @reader.all(@reader.query(INSTANCES).where(service: service).order(:id))
          rows.group_by { |row| row[:instance] }.map { |_name, group| group.max_by { |row| row[:last_seen_at] } }
        end

        def latest_runtime_rows(service)
          @reader.rows(@latest_runtime_sql, [service, service])
        end

        def distinct_services_sql
          "SELECT DISTINCT #{quote(:service)} FROM #{quote(INSTANCES)}"
        end

        # The newest runtime row of each instance: the minute is the instance's maximum, joined back to its row.
        def latest_runtime_sql
          table = quote(RUNTIME)
          instance = quote(:instance)
          minute = quote(:minute)
          service = quote(:service)
          latest = "SELECT #{instance}, MAX(#{minute}) AS #{minute} FROM #{table} " \
                   "WHERE #{service} = #{placeholder(1)} GROUP BY #{instance}"
          "SELECT r.* FROM #{table} r JOIN (#{latest}) latest " \
            "ON r.#{instance} = latest.#{instance} AND r.#{minute} = latest.#{minute} " \
            "WHERE r.#{service} = #{placeholder(2)} ORDER BY r.#{quote(:id)}"
        end

        def quote(name) = @database.dialect.quote(name)

        def placeholder(index) = @database.dialect.placeholder(index)
      end
    end
  end
end
