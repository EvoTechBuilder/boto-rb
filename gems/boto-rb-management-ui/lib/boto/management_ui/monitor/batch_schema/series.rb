# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # The routes and operations of a batch: one entry per label combination of a minute.
        module Series
          extend Checks

          def self.call(value, kind)
            list(value, kind).map { |item| entry(item, kind) }
          end

          def self.entry(item, kind)
            data = stringify(item, kind)
            labels = SERIES_LABELS.fetch(kind).to_h { |label| [label, label_value(label, data[label], kind)] }
            labels.merge(
              "count" => count(data["count"], "#{kind} count"),
              "sum" => number(data["sum"], "#{kind} sum"),
              "buckets" => buckets(data["buckets"], kind)
            )
          end

          def self.label_value(label, value, kind)
            return status(value, "#{kind} status") if label == "status"

            optional_text(value, "#{kind} #{label}", max: LABEL_LIMITS.fetch(label))
          end

          def self.buckets(value, name)
            valid = value.is_a?(Array) && value.size == BUCKET_COUNT
            raise Invalid, "#{name} buckets must have #{BUCKET_COUNT} counts" unless valid

            value.each { |bucket| count(bucket, "#{name} bucket") }
          end
        end
      end
    end
  end
end
