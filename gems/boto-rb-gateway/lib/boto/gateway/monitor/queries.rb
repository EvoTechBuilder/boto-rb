# frozen_string_literal: true

require "time"

module Boto
  module Gateway
    module Monitor
      # What the panel asks for, as hashes ready for JSON.
      #
      # Every series query SUMS the rows of the same minute and labels (count, sum and each bucket position); it
      # never reads "the" row. With several gateway replicas on Postgres there can be more than one row for the
      # same service, minute and labels, and the sum is what keeps the numbers right.
      class Queries
        DEFAULT_STALE_AFTER = 120
        DEFAULT_TRACE_LIMIT = 50
        BROWSER_ERROR_SOURCE = "browser"
        # Seconds before the current minute read for the current state (latest minute and gc rates).
        CURRENT_LOOKBACK = 120
        SECONDS_PER_MINUTE = 60

        def self.iso(time)
          time&.getutc&.iso8601
        end

        def initialize(store:, clock: Time, stale_after: DEFAULT_STALE_AFTER)
          @store = store
          @clock = clock
          @stale_after = stale_after
        end

        def solution(period:)
          period = Period.parse(period)
          all = service_names.to_h { |name| [name, @store.instances(name)] }
          live = all.transform_values { |infos| live_only(infos) }
          live_infos = live.values.flatten
          Points.summary(solution_point(period), period.seconds).merge(
            "period" => period.name, "services" => live.count { |_name, infos| infos.any? },
            "instances" => live_infos.size, "in_flight" => live_infos.sum { |info| info["in_flight"].to_i },
            "last_batch_at" => self.class.iso(all.values.flatten.map { |info| info["last_seen"] }.max)
          )
        end

        def services(period:)
          period = Period.parse(period)
          { "services" => service_names.map { |name| service_card(name, period) } }
        end

        def routes(service:, period:)
          period = Period.parse(period)
          groups = route_rows(service, period).group_by { |row| route_key(row) }
          flagged = n_plus_one_keys(service, period)
          entries = groups.map do |key, rows|
            route_entry(key, rows, period).merge("n_plus_one" => flagged.include?(key))
          end
          { "routes" => entries.sort_by { |entry| [entry["route"].nil? ? 1 : 0, -entry["requests"]] } }
        end

        def charts(service:, period:)
          period = Period.parse(period)
          from, to = period.window(@clock.now)
          Charts.new(step: period.step, from: from, to: to)
                .build(route_rows(service, period), runtime_rows(service, from, to))
        end

        def errors(service:, period:)
          period = Period.parse(period)
          { "errors" => recent_errors(service, period, Store::DEFAULT_ERROR_SOURCE) }
        end

        def browser_errors(service:, period:)
          period = Period.parse(period)
          errors = recent_errors(service, period, BROWSER_ERROR_SOURCE).map do |error|
            error.merge("browsers" => by_count(error["browsers"]))
          end
          { "errors" => errors }
        end

        def pages(service:, period:)
          period = Period.parse(period)
          from, to = period.window(@clock.now)
          BrowserView.new(period: period, from: from, to: to, rows: browser_series(service, period, "page"),
                          errors: recent_errors(service, period, BROWSER_ERROR_SOURCE)).call
        end

        def browser_calls(service:, period:)
          period = Period.parse(period)
          rows = browser_series(service, period, "browser_call")
          routes_by_ref = rows.map { |row| row["ref"] }.uniq.to_h { |ref| [ref, route_rows(ref, period)] }
          { "browser_calls" => BrowserCalls.new(rows, routes_by_ref:).call }
        end

        def n_plus_ones(service:, period:)
          period = Period.parse(period)
          groups = recent_n_plus_ones(service, period)
          { "n_plus_ones" => groups.sort_by { |entry| -Time.iso8601(entry["last_at"]).to_i } }
        end

        def traces(service:, limit: DEFAULT_TRACE_LIMIT)
          { "traces" => @store.traces(service, limit: limit).map { |trace| trace.except("spans") } }
        end

        def trace(service:, trace_id:)
          found = @store.trace(service, trace_id)
          return unless found

          TraceTree.new(store: @store).call(found.merge("service" => service))
        end

        def runtime(service:)
          live = live_instances(service)
          rows = live_runtime(service, live)
          { "instances" => live.map { |info| RuntimeView.instance_view(rows_of(rows, info), info, current_minute) } }
        end

        private

        def solution_point(period)
          Points.total(service_names.flat_map { |name| route_rows(name, period) })
        end

        def service_card(name, period)
          rows = route_rows(name, period)
          live = live_instances(name)
          current = RuntimeView.totals(RuntimeView.current(live_runtime(name, live), current_minute))
          Points.summary(Points.total(rows), period.seconds).merge(
            "name" => name, "kind" => kind_of(name, period), "health" => nil, "instances" => live.size,
            "spark" => Points.spark(rows, @clock.now).map { |count| count / SECONDS_PER_MINUTE.to_f },
            "cpu" => current["cores"], "cpu_limit" => current["cpu_limit"],
            "memory" => current["memory"], "memory_limit" => current["memory_limit"]
          )
        end

        def route_key(row)
          row["route"].nil? ? [nil, nil] : [row["verb"], row["route"]]
        end

        def route_entry(key, rows, period)
          verb, route = key
          point = Points.total(rows)
          Points.summary(point, period.seconds).merge(
            "verb" => verb, "route" => route,
            "requests_per_minute" => point["count"] * SECONDS_PER_MINUTE / period.seconds.to_f,
            "spark" => Points.spark(rows, @clock.now)
          )
        end

        # Route keys with an N+1 group seen in the period, so the route list can flag them.
        def n_plus_one_keys(service, period)
          recent_n_plus_ones(service, period).map { |entry| route_key(entry) }
        end

        def recent_n_plus_ones(service, period)
          since = @clock.now - period.seconds
          @store.n_plus_ones(service).select { |entry| Time.iso8601(entry["last_at"]) >= since }
        end

        def service_names
          @store.services.sort
        end

        # A service with browser pages in the period is a spa; the gateway does not know the template of a service here.
        def kind_of(name, period)
          browser_series(name, period, "page").empty? ? "service" : "spa"
        end

        def recent_errors(service, period, source)
          since = @clock.now - period.seconds
          kept = @store.errors(service, source: source).select { |error| Time.iso8601(error["last_at"]) >= since }
          kept.sort_by { |error| -Time.iso8601(error["last_at"]).to_i }
        end

        def by_count(browsers)
          browsers.sort_by { |browser, count| [-count, browser] }.to_h
        end

        def route_rows(service, period)
          browser_series(service, period, "routes")
        end

        def browser_series(service, period, kind)
          from, to = period.window(@clock.now)
          @store.series(service: service, from: from, to: to).select { |row| row["kind"] == kind }
        end

        def runtime_rows(service, from, to)
          @store.runtime_series(service: service, from: from, to: to)
        end

        def live_runtime(service, live)
          from, to = current_window
          names = live.map { |info| info["instance"] }
          runtime_rows(service, from, to).select { |row| names.include?(row["instance"]) }
        end

        def current_minute
          Period.minute_floor(@clock.now)
        end

        def current_window
          [Time.at(current_minute - CURRENT_LOOKBACK).utc, Time.at(current_minute + SECONDS_PER_MINUTE).utc]
        end

        def live_instances(service)
          live_only(@store.instances(service))
        end

        def live_only(infos)
          cutoff = @clock.now - @stale_after
          infos.select { |info| info["last_seen"] >= cutoff }
        end

        def rows_of(rows, info)
          rows.select { |row| row["instance"] == info["instance"] }
        end
      end
    end
  end
end
