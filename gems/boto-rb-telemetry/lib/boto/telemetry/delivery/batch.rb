# frozen_string_literal: true

require "json"
require "socket"
require "time"

module Boto
  module Telemetry
    module Delivery
      # Builds one batch in the format of the monitor plan, from what the process collected since the last build.
      # `from` is the `to` of the previous batch, so consecutive batches cover the time without gaps.
      class Batch
        FORMAT_VERSION = 1
        WALL_CLOCK = -> { Time.now }

        # browser is the Browser::Collector of a project with browser: on; without it the batch has no browser keys.
        # streams is the Metrics::Streams observer of the app; without it the batch has no streams key.
        # jobs is the job monitor of the process (Boto::Jobs::Monitor); a nil drain leaves the jobs key out.
        def initialize(service:, process:, boto_version:, started_at:, collector:, traces:, errors:, n_plus_ones:,
                       runtime:, browser: nil, streams: nil, jobs: nil, instance: Socket.gethostname, clock: WALL_CLOCK)
          @service = service
          @instance = instance
          @process = process
          @boto_version = boto_version
          @started_at = started_at
          @collector = collector
          @traces = traces
          @errors = errors
          @n_plus_ones = n_plus_ones
          @runtime = runtime
          @browser = browser
          @streams = streams
          @jobs = jobs
          @clock = clock
          @from = started_at
        end

        def build
          to = @clock.call
          # Read the counts before the drains, which reset them.
          dropped = @traces.take_dropped + @errors.dropped + @n_plus_ones.dropped + browser_dropped
          series = @collector.drain
          batch = header(to).merge(series).merge(
            errors: @errors.drain, n_plus_ones: @n_plus_ones.drain, traces: @traces.drain,
            runtime: @runtime.read.merge(dropped:)
          )
          batch = batch.merge(@browser.drain) if @browser
          batch = batch.merge(streams: @streams.drain) if @streams
          batch = with_jobs(batch)
          @from = to
          batch
        end

        private

        def with_jobs(batch)
          jobs = @jobs&.drain
          jobs ? batch.merge(jobs:) : batch
        end

        def browser_dropped
          @browser ? @browser.take_dropped : 0
        end

        def header(to)
          {
            version: FORMAT_VERSION, service: @service, instance: @instance, process: @process,
            boto: @boto_version, started_at: iso(@started_at), from: iso(@from), to: iso(to)
          }
        end

        def iso(time)
          time.getutc.iso8601
        end
      end
    end
  end
end
