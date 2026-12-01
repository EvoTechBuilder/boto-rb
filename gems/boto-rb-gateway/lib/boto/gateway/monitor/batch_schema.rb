# frozen_string_literal: true

require "time"

module Boto
  module Gateway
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
        MAX_MESSAGE_LENGTH = 1000
        MAX_CLASS_LENGTH = 256
        MAX_FINGERPRINT_LENGTH = 600
        MAX_SPAN_NAME_LENGTH = 2000
        MAX_SQL_LENGTH = 1000
        MAX_N_PLUS_ONES = 50
        MAX_N_PLUS_ONE_FINGERPRINT_LENGTH = MAX_VERB_LENGTH + MAX_PATH_LENGTH + MAX_SQL_LENGTH + 2
        MAX_MEMORY_SOURCE_LENGTH = 64
        TRACE_ID_LENGTH = 32
        PARENT_ID_LENGTH = 16
        STATUS_RANGE = (100..599)
        REASONS = %w[sample error slow all parent n_plus_one].freeze
        SPAN_KINDS = %w[plugin operation sql http].freeze
        BUCKET_COUNT = 15
        SERIES_LABELS = { "routes" => %w[verb route status], "operations" => %w[name result] }.freeze
        LABEL_LIMITS = {
          "verb" => MAX_VERB_LENGTH, "route" => MAX_PATH_LENGTH, "name" => MAX_PATH_LENGTH, "result" => MAX_RESULT_LENGTH
        }.freeze
        ERROR_KEYS = %w[fingerprint class message location verb route count first_at last_at backtrace trace_id].freeze
        N_PLUS_ONE_KEYS = %w[fingerprint verb route sql count max_repeats first_at last_at trace_id].freeze
        TRACE_KEYS = %w[trace_id parent_id verb route path status started_at duration reason spans].freeze
        SPAN_KEYS = %w[id kind name start duration].freeze
        RUNTIME_KEYS = %w[cpu memory memory_limit cpu_limit gc_count dropped].freeze
        POOL_KEYS = %w[size in_use].freeze
        # Runtime fields the agent sends as deltas of the batch interval: the rows of a minute add them up.
        SUMMED_RUNTIME = %w[cpu gc_count dropped].freeze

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
              "n_plus_ones" => n_plus_ones(data["n_plus_ones"]),
              "traces" => list(data["traces"], "traces", max: MAX_TRACES).map { |item| TraceEntry.call(item) },
              "runtime" => Runtime.call(data["runtime"])
            }
          end

          private

          # Optional for batches of 0.27, which have no N+1 groups: null or missing means none.
          def n_plus_ones(value)
            return [] if value.nil?

            list(value, "n_plus_ones", max: MAX_N_PLUS_ONES).map { |item| NPlusOneEntry.call(item) }
          end

          def version(value)
            raise Invalid, "version must be #{VERSION}" unless value.is_a?(Integer) && value == VERSION

            value
          end

          def service(value)
            valid = value.is_a?(String) && value.length <= MAX_SERVICE_LENGTH && SERVICE_FORMAT.match?(value)
            raise Invalid, "service must match #{SERVICE_FORMAT.source}, up to #{MAX_SERVICE_LENGTH} characters" unless valid

            value
          end
        end
      end
    end
  end
end
