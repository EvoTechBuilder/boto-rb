# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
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

        def self.iso(time)
          time&.getutc&.iso8601
        end

        def initialize(store:, clock: Time, stale_after: DEFAULT_STALE_AFTER)
          @store = store
          @clock = clock
          @live = LiveInstances.new(store:, clock:, stale_after:)
          @cards = ServiceCards.new(store:, clock:, live: @live)
        end

        def solution(period:)
          period = Period.parse(period)
          all = @cards.names.to_h { |name| [name, @store.instances(name)] }
          live = all.transform_values { |infos| @live.only(infos) }
          live_infos = live.values.flatten
          Points.summary(@cards.total(period), period.seconds).merge(
            "period" => period.name, "services" => live.count { |_name, infos| infos.any? },
            "instances" => live_infos.size, "in_flight" => live_infos.sum { |info| info["in_flight"].to_i },
            "streams_open" => live_infos.sum { |info| info["streams_open"].to_i },
            "last_batch_at" => self.class.iso(all.values.flatten.map { |info| info["last_seen"] }.max)
          )
        end

        def services(period:)
          period = Period.parse(period)
          { "services" => @cards.cards(period) }
        end

        def routes(service:, period:)
          period = Period.parse(period)
          view = RouteView.new(period:, now: @clock.now, flagged: n_plus_one_keys(service, period),
                               streamed: stream_routes(service, period))
          { "routes" => view.call(route_rows(service, period)) }
        end

        def streams(service:, period:)
          period = Period.parse(period)
          { "open" => @live.of(service).sum { |info| info["streams_open"].to_i },
            "routes" => Streams.new(stream_rows(service, period)).call }
        end

        # The job counters of the period, the queue photo and the panel's actions; nil for a service without jobs.
        def jobs(service:, period:, job: nil)
          return unless @store.jobs?(service)

          period = Period.parse(period)
          from, to = period.window(@clock.now)
          rows = @store.job_counts(service:, from:, to:)
          JobsSummary.new(rows, job:, from:, to:, step: period.step).call
                     .merge(job_photo(service))
                     .merge("panel_actions" => @store.panel_actions?(service))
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
          live = @live.of(service)
          rows = @live.runtime(service, live)
          { "instances" => live.map { |info| RuntimeView.instance_view(rows_of(rows, info), info, current_minute) } }
        end

        private

        # Route keys with an N+1 group seen in the period, so the route list can flag them.
        def n_plus_one_keys(service, period)
          recent_n_plus_ones(service, period).map { |entry| RouteView.key(entry) }
        end

        # Routes with a stream in the period, by route only: the stream series have no verb.
        def stream_routes(service, period)
          stream_rows(service, period).map { |row| row["route"] }.uniq
        end

        def job_photo(service)
          cutoff = @live.cutoff
          snapshot = @store.job_snapshot(service)
          JobsPhoto.new(snapshot: snapshot, slots: @store.job_slots(service, since: cutoff), cutoff: cutoff,
                        actions: job_actions(service, snapshot)).call
        end

        def job_actions(service, snapshot)
          ids = snapshot ? snapshot.fetch("failed", {}).fetch("items", []).map { |item| item["id"] } : []
          @store.latest_job_actions(service, ids, now: @clock.now)
        end

        def stream_rows(service, period)
          from, to = period.window(@clock.now)
          @store.streams(service: service, from: from, to: to)
        end

        def recent_n_plus_ones(service, period)
          since = @clock.now - period.seconds
          @store.n_plus_ones(service).select { |entry| Time.iso8601(entry["last_at"]) >= since }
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

        def current_minute
          Period.minute_floor(@clock.now)
        end

        def rows_of(rows, info)
          rows.select { |row| row["instance"] == info["instance"] }
        end
      end
    end
  end
end
