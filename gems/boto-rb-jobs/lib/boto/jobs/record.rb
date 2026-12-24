# frozen_string_literal: true

module Boto
  module Jobs
    # A job as the queue hands it out: an immutable copy of its row. Built from the row's columns, so both databases
    # give the same types (SQLite may return a boolean as 0/1).
    class Record < Data.define(:id, :job, :queue, :priority, :params, :attempts, :deaths, :again, :run_at,
                               :scheduled_for, :instance_id, :owner)
      COLUMNS = %i[id job queue priority params attempts deaths again run_at scheduled_for instance_id owner].freeze
      TRUE_VALUES = [true, 1, "1", "t", "true"].freeze

      def self.from_row(columns, values)
        attributes = columns.zip(values).to_h
        new(**attributes, again: TRUE_VALUES.include?(attributes[:again]))
      end
    end
  end
end
