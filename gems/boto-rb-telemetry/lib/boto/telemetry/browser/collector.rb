# frozen_string_literal: true

module Boto
  module Telemetry
    module Browser
      # Keeps what the browsers post, as series of one worker: the pages by route (views and the Web Vitals), the calls
      # to the APIs by ref, operation and status, and the JS errors grouped. Drain hands the batch over and starts over.
      #
      # Units: timings are recorded in seconds (the ms are divided by 1000) and the CLS as it is, its score. The
      # buckets and the sum of each vital go out in those units. The sum of the calls goes out in ms.
      class Collector
        VITALS = %w[LCP INP CLS FCP TTFB].freeze
        CLS = "CLS"
        VIEWS = "views"
        OTHER_ROUTE = "(other)"
        MS = 1000.0
        # The timings' buckets hold every official limit (LCP 2.5 and 4 s, INP 200 and 500 ms, FCP 1.8 and 3 s, TTFB
        # 0.8 and 1.8 s), so the p75 of a page does not cross one by interpolation. The gateway keeps the same list.
        VITAL_BOUNDS = [0.1, 0.2, 0.3, 0.5, 0.8, 1.0, 1.5, 1.8, 2.5, 3.0, 4.0, 5.0, 7.5, 10].freeze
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
          @pages[label] ||= Page.new(0, VITALS.to_h { |metric| [metric, vital_histogram(metric)] })
        end

        def vital_histogram(metric)
          Histogram.new(metric == CLS ? Histogram::BOUNDARIES : VITAL_BOUNDS)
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

          { route:, metric:, count: histogram.count, sum: histogram.sum, buckets: histogram.buckets.dup }
        end

        def views_row(route, views)
          { route:, metric: VIEWS, count: views, sum: 0, buckets: EMPTY_BUCKETS.dup }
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
