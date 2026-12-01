# frozen_string_literal: true

module Boto
  module Telemetry
    # The HTTP server metrics of one project: the requests in flight and how long each one took.
    # Built after the SDK is configured; without it the instruments are the API's no-op ones.
    class RequestMetrics
      DURATION_NAME = "http.server.request.duration"
      ACTIVE_NAME = "http.server.active_requests"
      METER_NAME = "boto"
      ERROR_TYPE = "error.type"
      STATUS_INDEX = 0
      CLOCK = Process::CLOCK_MONOTONIC

      def initialize(project:, meter_provider: OpenTelemetry.meter_provider)
        meter = meter_provider.meter(METER_NAME)
        @project = project
        @duration = meter.create_histogram(DURATION_NAME, unit: "s", description: "Duration of HTTP server requests.")
        @active = meter.create_up_down_counter(ACTIVE_NAME, unit: "{request}",
                                                            description: "HTTP server requests in flight.")
      end

      def started(env)
        @active.add(1, attributes: base_attributes(env))
      end

      def finished(env, status, duration, error = nil)
        @active.add(-1, attributes: base_attributes(env))
        @duration.record(duration, attributes: duration_attributes(env, status, error))
      end

      # Counts the request while the block runs and records it when the block ends, also when it raises.
      def track(env)
        started_at = clock
        started(env)
        status = RequestSpan::SERVER_ERROR
        error = nil
        begin
          response = yield
          status = response[STATUS_INDEX]
          response
        rescue StandardError => error
          raise
        ensure
          finished(env, status, clock - started_at, error)
        end
      end

      private

      def base_attributes(env)
        { RequestSpan::HTTP_METHOD => env[RequestSpan::METHOD_KEY], RequestSpan::PROJECT_ATTRIBUTE => @project }
      end

      def duration_attributes(env, status, error)
        attributes = base_attributes(env).merge(RequestSpan::HTTP_STATUS => status)
        route = env[RequestSpan::ROUTE_KEY]
        attributes[RequestSpan::HTTP_ROUTE] = route if route
        type = error_type(env, status, error)
        attributes[ERROR_TYPE] = type if type
        attributes
      end

      # The exception class when there is one; a 5xx without exception is named by its status.
      def error_type(env, status, error)
        failure = error || env[RequestSpan::ERROR_KEY]
        return failure.class.name if failure

        status.to_s if status >= RequestSpan::SERVER_ERROR
      end

      def clock = Process.clock_gettime(CLOCK)
    end
  end
end
