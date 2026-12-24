# frozen_string_literal: true

require "test_helper"

module Boto
  module Jobs
    class RecordTest < Minitest::Test
      COLUMNS = %i[id job queue priority params attempts deaths again run_at scheduled_for instance_id owner].freeze

      def test_from_row_reads_the_columns_by_name
        record = Record.from_row(COLUMNS, row_with(id: 7, owner: "tok"))

        assert_equal [7, "tok"], [record.id, record.owner]
      end

      def test_again_is_a_boolean_whatever_the_database_returns
        [true, 1, "1", "t", "true"].each do |value|
          assert_same true, Record.from_row(COLUMNS, row_with(again: value)).again, value.inspect
        end
        [false, 0, "0", "f", nil].each do |value|
          assert_same false, Record.from_row(COLUMNS, row_with(again: value)).again, value.inspect
        end
      end

      def test_a_record_is_frozen
        assert_predicate Record.from_row(COLUMNS, row_with), :frozen?
      end

      private

      def row_with(again: false, **overrides)
        base = { id: 1, job: "Report", queue: "default", priority: 0, params: "{}", attempts: 0, deaths: 0,
                 again: again, run_at: 1, scheduled_for: nil, instance_id: nil, owner: nil }.merge(overrides)
        base.values_at(*COLUMNS)
      end
    end
  end
end
