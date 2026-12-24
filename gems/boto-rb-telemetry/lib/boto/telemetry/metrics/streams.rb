# frozen_string_literal: true

module Boto
  module Telemetry
    module Metrics
      # The stream observer of the app (App#stream_observer): counts the SSE streams of each route, by the reasons they
      # were refused or closed, and keeps how many are open in this process. A route gets its series on its first
      # event; every later event only adds to integers and hashes that already exist, so it allocates nothing.
      class Streams
        REJECTIONS = %i[max_connections max_per_client draining pubsub].freeze
        CLOSINGS = %i[end client max_duration shutdown overflow error pubsub].freeze
        COUNTERS = %i[opened resumed events_sent serialization_failures write_failures overflows].freeze
        # Streams are opened by GET, so their errors group under it in the errors of the batch.
        STREAM_VERB = "GET"

        Series = Struct.new(:counts, :rejected, :closed, :duration)

        attr_reader :open_streams
        # The errors of the agent: set when the agent starts, so a stream that fails before it has nothing to send to.
        attr_writer :errors

        def initialize
          @series = {}
          @open_streams = 0
          @errors = nil
        end

        def opened(route, resumed:)
          counts = series(route).counts
          counts[:opened] += 1
          counts[:resumed] += 1 if resumed
          @open_streams += 1
        end

        def rejected(route, reason)
          count(series(route).rejected, reason)
        end

        def closed(route, reason, duration)
          current = series(route)
          count(current.closed, reason)
          current.duration.record(duration)
          @open_streams -= 1
        end

        def event_sent(route) = count_event(route, :events_sent)

        def serialization_failed(route) = count_event(route, :serialization_failures)

        def write_failed(route) = count_event(route, :write_failures)

        def overflow(route) = count_event(route, :overflows)

        # The error is grouped with the others of the batch; it has no trace, since the stream is not a request.
        def failed(route, error)
          @errors&.record(error, verb: STREAM_VERB, route:)
        end

        # Returns what the routes recorded since the last drain and zeroes it; the open gauge is kept.
        def drain
          rows = []
          @series.each { |route, current| rows << take_row(route, current) unless quiet?(current) }
          { open: @open_streams, routes: rows }
        end

        private

        def series(route)
          @series[route] ||= Series.new(COUNTERS.to_h { [it, 0] }, REJECTIONS.to_h { [it, 0] },
                                        CLOSINGS.to_h { [it, 0] }, Histogram.new)
        end

        # An unknown reason is ignored: the core's reasons are fixed, and a new one should not add a key per batch.
        def count(totals, reason)
          totals[reason] += 1 if totals.key?(reason)
        end

        def count_event(route, name)
          series(route).counts[name] += 1
        end

        def quiet?(current)
          current.duration.empty? && [current.counts, current.rejected, current.closed].all? { it.values.all?(&:zero?) }
        end

        def take_row(route, current)
          take(current.counts).merge(route:, rejected: take(current.rejected), closed: take(current.closed),
                                     duration: current.duration.take)
        end

        # Copies the totals and subtracts the copy, as Histogram#take does, so a count made during the drain stays.
        def take(totals)
          snapshot = totals.dup
          snapshot.each_key { |key| totals[key] -= snapshot[key] }
          snapshot
        end
      end
    end
  end
end
