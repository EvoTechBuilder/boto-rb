# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/chunk_fixtures"

module Boto
  module Jobs
    module Batch
      class TallyTest < Minitest::Test
        def test_counters_add_the_chunk_to_the_saved_totals
          step = ChunkFixtures.step_record(read_count: 10, filtered_count: 1, skipped_count: 2, written_count: 7,
                                           retry_count: 3)
          tally = Tally.new(step)
          tally.read_item
          tally.filter_item
          tally.skip_item
          tally.retry_attempt

          assert_equal({ read_count: 11, filtered_count: 2, skipped_count: 3, written_count: 9, retry_count: 4 },
                       tally.counters(2))
        end

        def test_skipped_total_counts_the_skips_of_earlier_runs
          tally = Tally.new(ChunkFixtures.step_record(skipped_count: 4))
          tally.skip_item

          assert_equal 5, tally.skipped_total
        end

        def test_an_empty_chunk_has_nothing_to_commit_but_a_skip_makes_it_count
          tally = Tally.new(ChunkFixtures.step_record)

          assert_predicate tally, :empty?
          tally.skip_item

          refute_predicate tally, :empty?
        end
      end
    end
  end
end
