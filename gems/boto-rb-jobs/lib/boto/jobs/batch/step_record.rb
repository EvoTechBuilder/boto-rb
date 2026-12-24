# frozen_string_literal: true

require "json"

module Boto
  module Jobs
    module Batch
      # A step of one run of an instance, as the table holds it. The checkpoint is the decoded JSON, or nil.
      class StepRecord < Data.define(:id, :instance_id, :run, :name, :position, :status, :read_count, :filtered_count,
                                     :skipped_count, :written_count, :retry_count, :checkpoint)
        COLUMNS = %i[id instance_id run name position status read_count filtered_count skipped_count written_count
                     retry_count checkpoint].freeze
        SQL_COLUMNS = COLUMNS.join(", ")

        def self.from_row(columns, values)
          attributes = columns.zip(values).to_h
          attributes[:checkpoint] = decode(attributes[:checkpoint])
          new(**attributes)
        end

        def self.encode(value) = value.nil? ? nil : JSON.generate(value)

        def self.decode(text) = text.nil? ? nil : JSON.parse(text)
      end
    end
  end
end
