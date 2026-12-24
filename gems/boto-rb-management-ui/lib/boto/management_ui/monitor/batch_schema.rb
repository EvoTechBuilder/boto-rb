# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
    module Monitor
      # Validates a batch sent by a service and returns a normalized copy: only the known keys, with checked types.
      module BatchSchema
        extend Checks

        class Invalid < StandardError; end

        VERSION = 1
        SERVICE_FORMAT = /\A[a-z][a-z0-9_]*\z/
        MAX_SERVICE_LENGTH = 128
        MAX_INSTANCE_LENGTH = 128
        MAX_BOTO_LENGTH = 32
        MAX_TRACES = 200
        MAX_ERRORS = 100
        MAX_SPANS = 200
        MAX_BACKTRACE = 50
        MAX_BACKTRACE_LINE = 512
        MAX_VERB_LENGTH = 16
        MAX_PATH_LENGTH = 512
        MAX_RESULT_LENGTH = 64
        MAX_OPERATION_LENGTH = 256
        MAX_MESSAGE_LENGTH = 1000
        MAX_CLASS_LENGTH = 256
        MAX_FINGERPRINT_LENGTH = 600
        MAX_SPAN_NAME_LENGTH = 2000
        MAX_SQL_LENGTH = 1000
        MAX_N_PLUS_ONES = 50
        MAX_N_PLUS_ONE_FINGERPRINT_LENGTH = MAX_VERB_LENGTH + MAX_PATH_LENGTH + MAX_SQL_LENGTH + 2
        MAX_PAGES = 200
        MAX_BROWSER_CALLS = 200
        MAX_BROWSER_ERRORS = 100
        MAX_BROWSERS = 20
        MAX_BROWSER_LENGTH = 64
        MAX_MEMORY_SOURCE_LENGTH = 64
        TRACE_ID_LENGTH = 32
        PARENT_ID_LENGTH = 16
        STATUS_RANGE = (100..599)
        REASONS = %w[sample error slow all parent n_plus_one].freeze
        SPAN_KINDS = %w[plugin operation sql http browser fetch].freeze
        PAGE_METRICS = %w[LCP INP CLS FCP TTFB views].freeze
        BUCKET_COUNT = 15
        SERIES_LABELS = {
          "routes" => %w[verb route status operation], "operations" => %w[name result],
          "page" => %w[route metric], "browser_call" => %w[ref operation status]
        }.freeze
        # Batch key to the kind its entries are stored under in the series.
        SERIES_KINDS = { "routes" => "routes", "operations" => "operations", "pages" => "page",
                         "browser_calls" => "browser_call" }.freeze
        # Batch key to the source its errors are stored under.
        ERROR_SOURCES = { "errors" => "server", "browser_errors" => "browser" }.freeze
        LABEL_LIMITS = {
          "verb" => MAX_VERB_LENGTH, "route" => MAX_PATH_LENGTH, "name" => MAX_PATH_LENGTH, "result" => MAX_RESULT_LENGTH,
          "operation" => MAX_OPERATION_LENGTH
        }.freeze
        ERROR_KEYS = %w[fingerprint class message location verb route count first_at last_at backtrace trace_id].freeze
        N_PLUS_ONE_KEYS = %w[fingerprint verb route sql count max_repeats first_at last_at trace_id].freeze
        PAGE_KEYS = %w[route metric count sum buckets].freeze
        BROWSER_CALL_KEYS = %w[ref operation status count sum buckets].freeze
        BROWSER_ERROR_KEYS = %w[
          fingerprint class message location route count first_at last_at backtrace browsers
        ].freeze
        TRACE_KEYS = %w[trace_id parent_id verb route path status started_at duration reason spans].freeze
        SPAN_KEYS = %w[id kind name start duration].freeze
        RUNTIME_KEYS = %w[cpu memory memory_limit cpu_limit gc_count dropped].freeze
        POOL_KEYS = %w[size in_use].freeze
        # Runtime fields the agent sends as deltas of the batch interval: the rows of a minute add them up.
        SUMMED_RUNTIME = %w[cpu gc_count dropped].freeze
        MAX_STREAM_ROUTES = 200
        # The fixed reasons of the stream observer: a reason the gateway does not know is left out of the batch.
        STREAM_COUNTERS = %w[opened resumed events_sent serialization_failures write_failures overflows].freeze
        STREAM_REJECTIONS = %w[max_connections max_per_client draining pubsub].freeze
        STREAM_CLOSINGS = %w[end client max_duration shutdown overflow error pubsub].freeze

        class << self
          def validate(batch)
            data = stringify(batch, "batch")
            {
              "version" => version(data["version"]),
              "service" => service(data["service"]),
              "instance" => text(data["instance"], "instance", max: MAX_INSTANCE_LENGTH),
              "boto" => text(data["boto"], "boto", max: MAX_BOTO_LENGTH),
              "process" => count(data["process"], "process"),
              "started_at" => timestamp(data["started_at"], "started_at"),
              "from" => timestamp(data["from"], "from"),
              "to" => timestamp(data["to"], "to"),
              "in_flight" => count(data["in_flight"], "in_flight"),
              "routes" => Series.call(data["routes"], "routes"),
              "operations" => Series.call(data["operations"], "operations"),
              "errors" => list(data["errors"], "errors", max: MAX_ERRORS).map { |item| ErrorEntry.call(item) },
              "n_plus_ones" => optional_list(data["n_plus_ones"], "n_plus_ones", max: MAX_N_PLUS_ONES) do |item|
                NPlusOneEntry.call(item)
              end,
              "pages" => optional_list(data["pages"], "pages", max: MAX_PAGES) { |item| PageEntry.call(item) },
              "browser_calls" => optional_list(data["browser_calls"], "browser_calls", max: MAX_BROWSER_CALLS) do |item|
                BrowserCallEntry.call(item)
              end,
              "browser_errors" => optional_list(data["browser_errors"], "browser_errors",
                                                max: MAX_BROWSER_ERRORS) do |item|
                BrowserErrorEntry.call(item)
              end,
              "streams" => Streams.call(data["streams"]),
              "jobs" => Jobs.call(data["jobs"]),
              "traces" => list(data["traces"], "traces", max: MAX_TRACES).map { |item| TraceEntry.call(item) },
              "runtime" => Runtime.call(data["runtime"])
            }
          end

          private

          # Optional keys, added after the first batches: null or missing means none.
          def optional_list(value, name, max:, &entry)
            return [] if value.nil?

            list(value, name, max: max).map(&entry)
          end

          def version(value)
            raise Invalid, "version must be #{VERSION}" unless value.is_a?(Integer) && value == VERSION

            value
          end

          def service(value)
            valid = value.is_a?(String) && value.length <= MAX_SERVICE_LENGTH && SERVICE_FORMAT.match?(value)
            unless valid
              raise Invalid,
                    "service must match #{SERVICE_FORMAT.source}, up to #{MAX_SERVICE_LENGTH} characters"
            end

            value
          end
        end
      end
    end
  end
end
