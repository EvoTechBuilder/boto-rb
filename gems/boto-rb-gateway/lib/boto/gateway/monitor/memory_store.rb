# frozen_string_literal: true

require "time"

module Boto
  module Gateway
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
          @max_traces = max_traces
          @max_errors = max_errors
          @clock = clock
          @mutex = Mutex.new
          @series = {}
          @runtime_rows = {}
          @traces = {}
          @errors = {}
          @n_plus_ones = {}
          @instances = {}
        end

        def ingest(batch, received_at:)
          @mutex.synchronize do
            prune(@clock.now)
            service = batch["service"]
            minute = minute_of(batch["to"])
            add_series(service, minute, batch)
            add_runtime(service, minute, batch)
            @traces[service] = (@traces.fetch(service, []) + batch["traces"]).last(@max_traces)
            BatchSchema::ERROR_SOURCES.each { |key, source| add_errors(service, batch[key], source) }
            add_n_plus_ones(service, batch["n_plus_ones"])
            record_instance(service, batch, received_at)
          end
          nil
        end

        def services
          read { @instances.keys }
        end

        def instances(service)
          read { @instances.fetch(service, {}).map { |name, info| info.merge("instance" => name) } }
        end

        def series(service:, from:, to:)
          read do
            @series.filter_map do |(name, minute, kind, labels), point|
              next unless name == service && minute >= from.to_i && minute < to.to_i

              { "minute" => Time.at(minute).utc, "kind" => kind }.merge(labels, point)
            end.sort_by { |row| row["minute"] }
          end
        end

        def runtime_series(service:, from:, to:)
          read do
            @runtime_rows.filter_map do |(name, minute, _instance, _process), row|
              row if name == service && minute >= from.to_i && minute < to.to_i
            end.sort_by { |row| row["minute"] }
          end
        end

        def errors(service, source: DEFAULT_ERROR_SOURCE)
          read { @errors.fetch(service, {}).values.select { |error| error["source"] == source } }
        end

        def n_plus_ones(service)
          read { @n_plus_ones.fetch(service, {}).values }
        end

        def traces_by_id(trace_id)
          read do
            @traces.flat_map do |service, traces|
              traces.select { |trace| trace["trace_id"] == trace_id }.map { |trace| trace.merge("service" => service) }
            end
          end
        end

        def traces(service, limit:)
          read { @traces.fetch(service, []).last(limit).reverse }
        end

        def trace(service, trace_id)
          read { @traces.fetch(service, []).find { |trace| trace["trace_id"] == trace_id } }
        end

        def runtime(service)
          read { @instances.fetch(service, {}).transform_values { |info| info["runtime"] } }
        end

        private

        def read
          @mutex.synchronize do
            prune(@clock.now)
            yield
          end
        end

        def add_series(service, minute, batch)
          BatchSchema::SERIES_KINDS.each do |key, kind|
            labels = BatchSchema::SERIES_LABELS.fetch(kind)
            batch[key].each { |entry| merge_point(service, minute, kind, entry, labels) }
          end
        end

        def merge_point(service, minute, kind, entry, labels)
          point = (@series[[service, minute, kind, entry.slice(*labels)]] ||= empty_point)
          point["count"] += entry["count"]
          point["sum"] += entry["sum"]
          point["buckets"] = point["buckets"].zip(entry["buckets"]).map { |total, bucket| total + bucket }
        end

        def empty_point
          { "count" => 0, "sum" => 0, "buckets" => Array.new(BatchSchema::BUCKET_COUNT, 0) }
        end

        # Like the SQL runtime table: summed fields add up within the minute, the others keep the last batch.
        def add_runtime(service, minute, batch)
          key = [service, minute, batch["instance"], batch["process"]]
          incoming = runtime_row(minute, batch)
          @runtime_rows[key] = @runtime_rows.key?(key) ? sum_runtime(@runtime_rows[key], incoming) : incoming
        end

        def runtime_row(minute, batch)
          { "minute" => Time.at(minute).utc, "instance" => batch["instance"], "process" => batch["process"],
            "in_flight" => batch["in_flight"] }.merge(batch["runtime"])
        end

        def sum_runtime(previous, incoming)
          previous.merge(incoming) do |column, old, new|
            BatchSchema::SUMMED_RUNTIME.include?(column) ? add_values(old, new) : new
          end
        end

        def add_values(old, new)
          return new if old.nil?
          return old if new.nil?

          old + new
        end

        # Errors are keyed by source and fingerprint; delete and set moves the updated one to the end, so the cap
        # drops the oldest.
        def add_errors(service, errors, source)
          known = @errors.fetch(service, {})
          errors.each { |error| remember_error(known, error.merge("source" => source)) }
          @errors[service] = known.to_a.last(@max_errors).to_h
        end

        def remember_error(known, error)
          key = [error["source"], error["fingerprint"]]
          previous = known.delete(key)
          known[key] = previous ? merge_error(previous, error) : error
        end

        def merge_error(previous, error)
          merged = error.merge("count" => previous["count"] + error["count"], "first_at" => previous["first_at"])
          return merged unless error.key?("browsers")

          merged.merge("browsers" => sum_browsers(previous["browsers"], error["browsers"]))
        end

        def sum_browsers(previous, incoming)
          previous.merge(incoming) { |_browser, old, new| old + new }
        end

        # One group per fingerprint: the count adds up, the biggest max_repeats wins, and first_at stays.
        def add_n_plus_ones(service, n_plus_ones)
          known = (@n_plus_ones[service] ||= {})
          n_plus_ones.each do |entry|
            previous = known[entry["fingerprint"]]
            known[entry["fingerprint"]] = previous ? merge_n_plus_one(previous, entry) : entry
          end
        end

        def merge_n_plus_one(previous, entry)
          entry.merge(
            "count" => previous["count"] + entry["count"],
            "max_repeats" => [previous["max_repeats"], entry["max_repeats"]].max, "first_at" => previous["first_at"]
          )
        end

        def record_instance(service, batch, received_at)
          instances = (@instances[service] ||= {})
          instances[batch["instance"]] = {
            "last_seen" => received_at, "started_at" => Time.iso8601(batch["started_at"]),
            "process" => batch["process"],
            "in_flight" => batch["in_flight"], "runtime" => batch["runtime"]
          }
        end

        def prune(now)
          cutoff = now - @window
          @series.delete_if { |(_name, minute, _kind, _labels), _point| minute < cutoff.to_i }
          @runtime_rows.delete_if { |(_name, minute, _instance, _process), _row| minute < cutoff.to_i }
          @traces.transform_values! { |traces| traces.reject { |trace| stale?(trace["started_at"], cutoff) } }
          @errors.each_value { |known| known.delete_if { |_fingerprint, error| stale?(error["last_at"], cutoff) } }
          @n_plus_ones.each_value { |known| known.delete_if { |_fingerprint, entry| stale?(entry["last_at"], cutoff) } }
          @instances.each_value { |instances| instances.delete_if { |_name, info| info["last_seen"] < cutoff } }
          @instances.delete_if { |_service, instances| instances.empty? }
        end

        def stale?(time, cutoff)
          Time.iso8601(time) < cutoff
        end

        def minute_of(time)
          seconds = Time.iso8601(time).to_i
          seconds - (seconds % SECONDS_PER_MINUTE)
        end
      end
    end
  end
end
