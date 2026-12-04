# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # Series points by service, minute, kind and labels. A batch adds into the point of its key, so the
        # instances of a service sum up.
        class SeriesTable
          def initialize
            @points = {}
          end

          def add(service, minute, batch)
            BatchSchema::SERIES_KINDS.each do |key, kind|
              labels = BatchSchema::SERIES_LABELS.fetch(kind)
              batch[key].each { |entry| merge_point(service, minute, kind, entry, labels) }
            end
          end

          def rows(service:, from:, to:)
            @points.filter_map do |(name, minute, kind, labels), point|
              next unless name == service && minute >= from.to_i && minute < to.to_i

              { "minute" => Time.at(minute).utc, "kind" => kind }.merge(labels, point)
            end.sort_by { |row| row["minute"] }
          end

          def prune(cutoff)
            @points.delete_if { |(_name, minute, _kind, _labels), _point| minute < cutoff.to_i }
          end

          private

          def merge_point(service, minute, kind, entry, labels)
            point = (@points[[service, minute, kind, entry.slice(*labels)]] ||= empty_point)
            point["count"] += entry["count"]
            point["sum"] += entry["sum"]
            point["buckets"] = point["buckets"].zip(entry["buckets"]).map { |total, bucket| total + bucket }
          end

          def empty_point
            { "count" => 0, "sum" => 0, "buckets" => Array.new(BatchSchema::BUCKET_COUNT, 0) }
          end
        end
      end
    end
  end
end
