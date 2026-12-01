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
          @traces = {}
          @errors = {}
          @instances = {}
        end

        def ingest(batch, received_at:)
          @mutex.synchronize do
            prune(@clock.now)
            service = batch["service"]
            add_series(service, minute_of(batch["to"]), batch)
            @traces[service] = (@traces.fetch(service, []) + batch["traces"]).last(@max_traces)
            add_errors(service, batch["errors"])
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

        def errors(service)
          read { @errors.fetch(service, {}).values }
        end

        def traces(service, limit:)
          read { @traces.fetch(service, []).last(limit).reverse }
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
          BatchSchema::SERIES_LABELS.each do |kind, labels|
            batch[kind].each { |entry| merge_point(service, minute, kind, entry, labels) }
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

        # Errors are keyed by fingerprint; delete and set moves the updated one to the end, so the cap drops the oldest.
        def add_errors(service, errors)
          known = @errors.fetch(service, {})
          errors.each { |error| remember_error(known, error) }
          @errors[service] = known.to_a.last(@max_errors).to_h
        end

        def remember_error(known, error)
          previous = known.delete(error["fingerprint"])
          known[error["fingerprint"]] = previous ? merge_error(previous, error) : error
        end

        def merge_error(previous, error)
          error.merge("count" => previous["count"] + error["count"], "first_at" => previous["first_at"])
        end

        def record_instance(service, batch, received_at)
          instances = (@instances[service] ||= {})
          instances[batch["instance"]] = {
            "last_seen" => received_at, "process" => batch["process"],
            "in_flight" => batch["in_flight"], "runtime" => batch["runtime"]
          }
        end

        def prune(now)
          cutoff = now - @window
          @series.delete_if { |(_name, minute, _kind, _labels), _point| minute < cutoff.to_i }
          @traces.transform_values! { |traces| traces.reject { |trace| stale?(trace["started_at"], cutoff) } }
          @errors.each_value { |known| known.delete_if { |_fingerprint, error| stale?(error["last_at"], cutoff) } }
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
