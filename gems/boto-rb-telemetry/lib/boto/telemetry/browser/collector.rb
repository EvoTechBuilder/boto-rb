# frozen_string_literal: true

module Boto
  module Telemetry
    module Browser
      # Keeps what the browsers post, as series of one worker: the pages by route (views and the Web Vitals), the calls
      # to the APIs by ref, operation and status, and the JS errors grouped. Drain hands the batch over and starts over.
      #
      # Units: vitals and calls are recorded in seconds into the same 15 buckets as the route series (the ms are
      # divided by 1000); the CLS is recorded as it is, since its thresholds are 0.1 and 0.25, and its sum goes out
      # times 1000 as an Integer. The sum of the calls goes out in ms.
      class Collector
        VITALS = %w[LCP INP CLS FCP TTFB].freeze
        CLS = "CLS"
        VIEWS = "views"
        OTHER_ROUTE = "(other)"
        MS = 1000.0
        CLS_SCALE = 1000
        EMPTY_BUCKETS = Array.new(Histogram::BOUNDARIES.size + 1, 0).freeze

        Page = Struct.new(:views, :vitals)

        def initialize(routes:, traces:, clock: Batch::WALL_CLOCK)
          @routes_limit = routes
          @traces = traces
          @errors = ErrorGroups.new(clock:)
          @pages = {}
          @calls = {}
          @dropped = 0
          @lock = Thread::Mutex.new
        end

        def record(payload)
          @lock.synchronize do
            label = route_label(payload.route)
            page = page_for(label)
            payload.events.each { |event| record_event(event, label, payload.browser, page) }
          end
        end

        # Counts a request the receiver refused for its volume.
        def count_dropped
          @lock.synchronize { @dropped += 1 }
        end

        def take_dropped
          @lock.synchronize do
            taken = @dropped + @errors.take_dropped
            @dropped = 0
            taken
          end
        end

        def drain
          @lock.synchronize do
            batch = { pages: page_rows, browser_calls: call_rows, browser_errors: @errors.drain }
            @pages = {}
            @calls = {}
            batch
          end
        end

        private

        def record_event(event, label, browser, page)
          case event
          when Payload::View then page.views += 1
          when Payload::Vital then record_vital(page, event)
          when Payload::Call then record_call(event, label)
          when Payload::JsError then @errors.record(event, route: label, browser:)
          end
        end

        # Past the limit a new route joins the "(other)" series, so the cardinality stays bounded.
        def route_label(route)
          return route if @pages.key?(route) || @pages.size < @routes_limit

          OTHER_ROUTE
        end

        def page_for(label)
          @pages[label] ||= Page.new(0, VITALS.to_h { |metric| [metric, Histogram.new] })
        end

        def record_vital(page, vital)
          seconds = vital.name == CLS ? vital.value : vital.value / MS
          page.vitals.fetch(vital.name).record(seconds)
        end

        def record_call(call, label)
          (@calls[[call.ref, call.op, call.status]] ||= Histogram.new).record(call.ms / MS)
          @traces.push(CallTrace.build(call, label)) if call.trace
        end

        def page_rows
          @pages.flat_map do |route, page|
            rows = page.vitals.filter_map { |metric, histogram| page_row(route, metric, histogram) }
            page.views.zero? ? rows : [views_row(route, page.views), *rows]
          end
        end

        def page_row(route, metric, histogram)
          return if histogram.empty?

          { route:, metric:, count: histogram.count, sum: vital_sum(metric, histogram.sum), buckets: histogram.buckets.dup }
        end

        def views_row(route, views)
          { route:, metric: VIEWS, count: views, sum: 0, buckets: EMPTY_BUCKETS.dup }
        end

        def vital_sum(metric, sum)
          metric == CLS ? (sum * CLS_SCALE).round : sum
        end

        def call_rows
          @calls.map do |(ref, operation, status), histogram|
            { ref:, operation:, status:, count: histogram.count, sum: (histogram.sum * MS).round(3),
              buckets: histogram.buckets.dup }
          end
        end
      end
    end
  end
end
