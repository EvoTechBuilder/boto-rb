# frozen_string_literal: true

require "time"

module Boto
  module Gateway
    module Monitor
      # Validates a batch sent by a service and returns a normalized copy: only the known keys, with checked types.
      module BatchSchema
        class Invalid < StandardError; end

        VERSION = 1
        SERVICE_FORMAT = /\A[a-z][a-z0-9_]*\z/
        MAX_INSTANCE_LENGTH = 128
        MAX_TRACES = 200
        MAX_ERRORS = 100
        BUCKET_COUNT = 15
        SERIES_LABELS = { "routes" => %w[verb route status], "operations" => %w[name result] }.freeze
        ERROR_KEYS = %w[fingerprint class message location verb route count first_at last_at backtrace trace_id].freeze
        TRACE_KEYS = %w[trace_id parent_id verb route path status started_at duration reason spans].freeze
        RUNTIME_KEYS = %w[cpu memory memory_limit cpu_limit gc_count dropped].freeze
        POOL_KEYS = %w[size in_use].freeze

        class << self
          def validate(batch)
            data = stringify(batch, "batch")
            {
              "version" => version(data["version"]),
              "service" => service(data["service"]),
              "instance" => instance(data["instance"]),
              "process" => count(data["process"], "process"),
              "from" => timestamp(data["from"], "from"),
              "to" => timestamp(data["to"], "to"),
              "in_flight" => count(data["in_flight"], "in_flight"),
              "routes" => series(data["routes"], "routes"),
              "operations" => series(data["operations"], "operations"),
              "errors" => list(data["errors"], "errors", max: MAX_ERRORS).map { |item| error(item) },
              "traces" => list(data["traces"], "traces", max: MAX_TRACES).map { |item| trace(item) },
              "runtime" => runtime(data["runtime"])
            }
          end

          private

          def version(value)
            raise Invalid, "version must be #{VERSION}" unless value.is_a?(Integer) && value == VERSION

            value
          end

          def service(value)
            raise Invalid, "service must match #{SERVICE_FORMAT.source}" unless value.is_a?(String) && SERVICE_FORMAT.match?(value)

            value
          end

          def instance(value)
            valid = value.is_a?(String) && value.length.between?(1, MAX_INSTANCE_LENGTH)
            raise Invalid, "instance must be a String of 1 to #{MAX_INSTANCE_LENGTH} characters" unless valid

            value
          end

          def count(value, name)
            raise Invalid, "#{name} must be an Integer >= 0" unless value.is_a?(Integer) && value >= 0

            value
          end

          def number(value, name)
            raise Invalid, "#{name} must be a number >= 0" unless value.is_a?(Numeric) && value >= 0

            value
          end

          def optional(value, name, type)
            raise Invalid, "#{name} must be a #{type} or null" unless value.nil? || value.is_a?(type)

            value
          end

          def timestamp(value, name)
            Time.iso8601(value)
            value
          rescue ArgumentError, TypeError
            raise Invalid, "#{name} must be an ISO 8601 time"
          end

          def stringify(value, name)
            raise Invalid, "#{name} must be an object" unless value.is_a?(Hash)

            value.transform_keys(&:to_s)
          end

          # Lists come with a cap, so one batch cannot make the store grow without limit.
          def list(value, name, max: nil)
            raise Invalid, "#{name} must be a list" unless value.is_a?(Array)
            raise Invalid, "#{name} has more than #{max} items" if max && value.size > max

            value
          end

          def series(value, name)
            list(value, name).map { |item| series_entry(item, name) }
          end

          def series_entry(item, kind)
            data = stringify(item, kind)
            labels = SERIES_LABELS.fetch(kind).to_h { |label| [label, label_value(data[label], "#{kind} #{label}")] }
            labels.merge(
              "count" => count(data["count"], "#{kind} count"),
              "sum" => number(data["sum"], "#{kind} sum"),
              "buckets" => buckets(data["buckets"], kind)
            )
          end

          def label_value(value, name)
            valid = value.nil? || value.is_a?(String) || value.is_a?(Integer)
            raise Invalid, "#{name} must be a String, an Integer or null" unless valid

            value
          end

          def buckets(value, name)
            raise Invalid, "#{name} buckets must have #{BUCKET_COUNT} counts" unless value.is_a?(Array) && value.size == BUCKET_COUNT

            value.each { |bucket| count(bucket, "#{name} bucket") }
          end

          def error(item)
            data = stringify(item, "error").slice(*ERROR_KEYS)
            raise Invalid, "error fingerprint must be a String" unless data["fingerprint"].is_a?(String)

            data.merge(
              "count" => count(data["count"], "error count"),
              "first_at" => timestamp(data["first_at"], "error first_at"),
              "last_at" => timestamp(data["last_at"], "error last_at")
            )
          end

          def trace(item)
            data = stringify(item, "trace").slice(*TRACE_KEYS)
            raise Invalid, "trace trace_id must be a String" unless data["trace_id"].is_a?(String)

            data.merge(
              "duration" => number(data["duration"], "trace duration"),
              "started_at" => timestamp(data["started_at"], "trace started_at"),
              "spans" => list(data["spans"], "trace spans")
            )
          end

          def runtime(value)
            stringify(value, "runtime").slice(*RUNTIME_KEYS, "memory_source", "pool")
                                       .to_h { |key, item| [key, runtime_value(key, item)] }
          end

          def runtime_value(key, item)
            case key
            when "memory_source" then optional(item, key, String)
            when "pool" then pool(item)
            else optional(item, key, Numeric)
            end
          end

          def pool(value)
            return nil if value.nil?

            stringify(value, "pool").slice(*POOL_KEYS).to_h { |key, item| [key, optional(item, key, Numeric)] }
          end
        end
      end
    end
  end
end
