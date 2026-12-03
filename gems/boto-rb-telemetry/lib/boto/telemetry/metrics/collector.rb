# frozen_string_literal: true

module Boto
  module Telemetry
    module Metrics
      # Keeps the request and operation series of one worker, and hands out their deltas on drain.
      #
      # Series are created at boot (routes) or on the first status/result seen, so recording does not
      # allocate. Recording takes no lock: a worker runs one reactor of fibers, and the sender thread
      # only calls drain. Drain holds a Mutex so two drains never overlap, and it subtracts what it copied
      # (Histogram#take) instead of zeroing, so a sample recorded during a drain goes to the next batch.
      class Collector
        KNOWN_METHODS = %w[GET HEAD POST PUT PATCH DELETE OPTIONS QUERY TRACE CONNECT].freeze
        OTHER_METHOD = "_OTHER"
        GET = "GET"
        HEAD = "HEAD"

        Series = Struct.new(:labels, :histogram)

        attr_reader :in_flight

        def initialize(routes:)
          @requests = {}
          @route_operations = {}
          @request_series = []
          @operations = {}
          @operation_series = []
          @in_flight = 0
          @drain_lock = Thread::Mutex.new
          (KNOWN_METHODS + [OTHER_METHOD]).each { |verb| @requests[verb] = { nil => {} } }
          routes.each { |verb, route, operation| add_route(verb, route, operation) }
        end

        def record_request(verb, route, status, seconds)
          verb = known_verb(verb)
          route = nil unless @requests[verb].key?(route)
          statuses = @requests[verb][route]
          series = statuses[status] ||= new_series(@request_series,
                                                   { verb:, route:, status:,
                                                     operation: @route_operations[[verb, route]] })
          series.histogram.record(seconds)
        end

        def record_operation(name, result, seconds)
          results = @operations[name] ||= {}
          series = results[result] ||= new_series(@operation_series, { name:, result: })
          series.histogram.record(seconds)
        end

        # True once any request was recorded: the request series are only created by the first one.
        def recorded? = !@request_series.empty?

        def request_started
          @in_flight += 1
        end

        def request_finished
          @in_flight -= 1
        end

        # Returns only the series recorded since the last drain, and zeroes them.
        def drain
          @drain_lock.synchronize do
            { routes: drain_list(@request_series), operations: drain_list(@operation_series), in_flight: @in_flight }
          end
        end

        private

        # The core answers HEAD from the GET endpoint, so each GET route also gets a HEAD series,
        # with the same operation.
        def add_route(verb, route, operation)
          @requests[known_verb(verb)][route] ||= {}
          @route_operations[[known_verb(verb), route]] = operation
          return unless verb == GET

          @requests[HEAD][route] ||= {}
          @route_operations[[HEAD, route]] = operation
        end

        def known_verb(verb)
          KNOWN_METHODS.include?(verb) ? verb : OTHER_METHOD
        end

        def new_series(list, labels)
          Series.new(labels, Histogram.new).tap { |series| list << series }
        end

        def drain_list(list)
          rows = []
          list.each do |series|
            next if series.histogram.empty?

            rows << series.labels.merge(series.histogram.take)
          end
          rows
        end
      end
    end
  end
end
