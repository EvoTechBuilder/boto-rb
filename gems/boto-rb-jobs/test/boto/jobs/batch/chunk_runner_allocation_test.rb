# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/chunk_fixtures"

module Boto
  module Jobs
    module Batch
      # The objects the loop allocates per item do not grow with the chunk size: a chunk is a fixed cost over its items.
      class ChunkRunnerAllocationTest < Minitest::Test
        include ChunkFixtures

        ITEMS = Array.new(2_000) { "item-#{it}".freeze }.freeze
        # Measured at about 2 objects an item for a chunk of 500 (the checkpoint hash and the blocks of the reads).
        CEILING_PER_ITEM = 4

        def allocations_per_item(chunk:)
          runner = ChunkRunner.new(pool: FakePool.new, steps: FakeSteps.new, record: nil,
                                   params: ChunkFixtures.params(items: ITEMS), sleeper: ->(_seconds) {})
          step_class = ChunkFixtures.step_class(chunk:, processor: false)
          runner.call(step_class, ChunkFixtures.step_record)

          before = GC.stat(:total_allocated_objects)
          runner.call(step_class, ChunkFixtures.step_record)
          (GC.stat(:total_allocated_objects) - before).fdiv(ITEMS.size)
        end

        def test_objects_per_item_stay_under_the_ceiling
          assert_operator allocations_per_item(chunk: 500), :<=, CEILING_PER_ITEM
        end

        # A chunk costs a fixed number of objects, so a bigger chunk spreads it over more items: the cost per item
        # does not grow with the chunk size.
        def test_objects_per_item_do_not_grow_with_the_chunk_size
          small = allocations_per_item(chunk: 10)
          large = allocations_per_item(chunk: 500)

          assert_operator large, :<=, small + 0.5
        end
      end
    end
  end
end
