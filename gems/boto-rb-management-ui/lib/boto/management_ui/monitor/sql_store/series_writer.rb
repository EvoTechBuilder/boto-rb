# frozen_string_literal: true

require "json"

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # Adds the routes and operations of a batch to the per-minute series, summing with what is already there.
        class SeriesWriter
          TABLE = :boto_monitor_series
          EMPTY_POINT = { count: 0, sum: 0.0, buckets: Array.new(BatchSchema::BUCKET_COUNT, 0) }.freeze

          def initialize(reader, statements)
            @reader = reader
            @statements = statements
          end

          def write(service, minute, batch)
            BatchSchema::SERIES_KINDS.each do |key, kind|
              labels = BatchSchema::SERIES_LABELS.fetch(kind)
              batch[key].each { |entry| add(service, minute, kind, labels, entry) }
            end
          end

          private

          # Labels that do not apply to the kind are null, and the key matches IS NULL, so the row is found.
          # Two gateway workers on Postgres can insert the same key at once (no unique index takes nulls), so only
          # the row read is updated; the queries sum the rows of a key.
          def add(service, minute, kind, labels, entry)
            key = { service: service, minute: minute, kind: kind }.merge(entry.slice(*labels).transform_keys(&:to_sym))
            previous = @reader.locked_first(@reader.query(TABLE).where(**key))
            if previous
              @statements.update(TABLE, { id: previous[:id] }, total(point_of(previous), entry))
            else
              @statements.insert(TABLE, key.merge(total(EMPTY_POINT, entry)))
            end
          end

          def point_of(row)
            { count: row[:count], sum: row[:sum], buckets: JSON.parse(row[:buckets]) }
          end

          def total(point, entry)
            {
              count: point[:count] + entry["count"],
              sum: point[:sum] + entry["sum"],
              buckets: JSON.generate(point[:buckets].zip(entry["buckets"]).map { |old, new| old + new })
            }
          end
        end
      end
    end
  end
end
