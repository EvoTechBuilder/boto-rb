# frozen_string_literal: true

require "test_helper"
require "async"
require "csv"
require_relative "../../../support/chunk_fixtures"

module Boto
  module Jobs
    module Batch
      # The chunk loop without a database: the fakes keep the saves, and the store lambda keeps what was written.
      class ChunkRunnerTest < Minitest::Test
        include ChunkFixtures

        KEY = Boto::Concurrency::TRANSACTION_KEY

        class ReadFlaky < ChunkFixtures::ArrayReader
          def read
            raise params[:read_failures].shift unless params[:read_failures].empty?

            super
          end
        end

        class ClosingReader < ChunkFixtures::ArrayReader
          def close = params[:closes] << :closed
        end

        def setup
          @pool = FakePool.new
          @steps = FakeSteps.new
          @written = []
          @sleeps = []
          @depths = []
        end

        def run_step(step_class, items, step: ChunkFixtures.step_record, stop: -> { false }, **extra)
          store = extra.delete(:store) || ->(chunk) { @written.concat(chunk) }
          params = ChunkFixtures.params(items:, store:, **extra)
          ChunkRunner.new(pool: @pool, steps: @steps, record: nil, params:, stop:, sleeper: method(:record_sleep))
                     .call(step_class, step)
        end

        def record_sleep(seconds)
          @sleeps << seconds
          @depths << @pool.depth
        end

        def saved_counters
          @steps.saves.map { it.slice(:read_count, :filtered_count, :skipped_count, :written_count, :retry_count) }
        end

        def test_an_exact_number_of_chunks_saves_each_one_and_stops_at_the_end
          result = run_step(ChunkFixtures.step_class(chunk: 2), %w[a b c d])

          assert_equal :finished, result.status
          assert_equal %w[a b c d], @written
          assert_equal 2, @steps.saves.size
          assert_equal({ "at" => 4 }, result.step.checkpoint)
        end

        def test_a_partial_last_chunk_ends_the_run_without_an_extra_read
          result = run_step(ChunkFixtures.step_class(chunk: 2), %w[a b c])

          assert_equal :finished, result.status
          assert_equal %w[a b c], @written
          assert_equal 2, @steps.saves.size
          assert_equal({ "at" => 3 }, @steps.saves.last[:checkpoint])
        end

        def test_zero_items_finish_without_a_save
          result = run_step(ChunkFixtures.step_class, [])

          assert_equal :finished, result.status
          assert_empty @steps.saves
          assert_empty @written
        end

        def test_a_chunk_filtered_out_entirely_still_saves_its_counters_and_checkpoint
          step_class = ChunkFixtures.step_class(chunk: 2) { skip_on ProbeError, limit: 1 }
          result = run_step(step_class, %w[a b], transform: ->(_item) {})

          assert_equal :finished, result.status
          assert_empty @written
          assert_equal [{ read_count: 2, filtered_count: 2, skipped_count: 0, written_count: 0, retry_count: 0 }],
                       saved_counters
        end

        def test_stop_ends_the_run_after_the_chunk_in_progress
          result = run_step(ChunkFixtures.step_class(chunk: 2), %w[a b c d e], stop: -> { true })

          assert_equal :stopped, result.status
          assert_equal %w[a b], @written
          assert_equal({ "at" => 2 }, result.step.checkpoint)
        end

        def test_the_reader_is_closed_after_a_normal_run_and_after_an_error
          closes = []
          step_class = ChunkFixtures.step_class(chunk: 2) { reader ClosingReader }
          run_step(step_class, %w[a], closes:)
          refute_empty closes

          assert_raises(ProbeError) do
            run_step(ChunkFixtures.step_class(chunk: 2) { reader ClosingReader }, %w[a],
                     store: ->(_chunk) { raise ProbeError, "boom" }, closes:)
          end
          assert_equal 2, closes.size
        end

        def test_the_reader_is_closed_when_open_fails
          closes = []
          step_class = ChunkFixtures.step_class { reader Class.new(ClosingReader) { def open(_) = raise(ProbeError) } }

          assert_raises(ProbeError) { run_step(step_class, %w[a], closes:) }
          assert_equal 1, closes.size
        end

        def test_a_read_retry_tries_the_same_read_again_without_repeating_items
          step_class = ChunkFixtures.step_class(chunk: 2) do
            reader ReadFlaky
            retry_on TransientError, attempts: 3, wait: 2
          end
          run_step(step_class, %w[a b c], read_failures: [TransientError.new("x"), TransientError.new("y")])

          assert_equal %w[a b c], @written
          assert_equal [2, 4], @sleeps
          assert_equal 2, @steps.saves.last[:retry_count]
        end

        def test_a_read_that_keeps_failing_ends_the_step_with_the_original_error
          step_class = ChunkFixtures.step_class(chunk: 2) do
            reader ReadFlaky
            retry_on TransientError, attempts: 2
          end
          error = assert_raises(TransientError) do
            run_step(step_class, %w[a], read_failures: [TransientError.new("1"), TransientError.new("2")])
          end

          assert_equal "2", error.message
          assert_empty @steps.saves
        end

        def test_a_processing_retry_counts_each_new_try_and_reprocesses_only_that_item
          calls = Hash.new(0)
          transform = lambda do |item|
            calls[item] += 1
            raise TransientError, item if item == "x" && calls[item] < 3

            item
          end
          step_class = ChunkFixtures.step_class(chunk: 3) { retry_on TransientError, attempts: 3, wait: 1 }
          run_step(step_class, %w[a x c], transform:)

          assert_equal({ "a" => 1, "x" => 3, "c" => 1 }, calls)
          assert_equal %w[a x c], @written
          assert_equal 2, @steps.saves.last[:retry_count]
        end

        def test_a_write_retry_rewrites_the_same_chunk_outside_the_transaction
          attempts = 0
          store = lambda do |chunk|
            attempts += 1
            raise TransientError, "busy" if attempts < 3

            @written.concat(chunk)
          end
          step_class = ChunkFixtures.step_class(chunk: 2) { retry_on TransientError, attempts: 3, wait: 1 }
          run_step(step_class, %w[a b], store:)

          assert_equal 3, attempts
          assert_equal %w[a b], @written
          assert_equal [1, 2], @sleeps
          assert_equal [0, 0], @depths
        end

        def test_a_skipped_read_takes_no_place_in_the_chunk
          step_class = ChunkFixtures.step_class(chunk: 2) do
            reader ReadFlaky
            skip_on ProbeError, limit: 5
          end
          run_step(step_class, %w[a b c], read_failures: [ProbeError.new("bad row")])

          assert_equal %w[a b c], @written
          assert_equal({ read_count: 2, filtered_count: 0, skipped_count: 1, written_count: 2, retry_count: 0 },
                       saved_counters.first)
        end

        def test_a_skipped_processing_item_is_left_out_and_counted
          transform = lambda do |item|
            raise ProbeError, item if item == "bad"

            item
          end
          step_class = ChunkFixtures.step_class(chunk: 3) { skip_on ProbeError, limit: 5 }
          run_step(step_class, %w[a bad c], transform:)

          assert_equal %w[a c], @written
          assert_equal 1, @steps.saves.last[:skipped_count]
        end

        def test_a_failed_result_is_skipped_by_its_code
          transform = ->(item) { item == "bad" ? Boto::Operation::Result.failure(:bad_item) : item }
          step_class = ChunkFixtures.step_class(chunk: 3) { skip_on :bad_item, limit: 5 }
          run_step(step_class, %w[a bad c], transform:)

          assert_equal %w[a c], @written
        end

        def test_a_failed_result_without_a_matching_rule_ends_the_step
          transform = ->(_item) { Boto::Operation::Result.failure(:bad_item, "nope") }
          error = assert_raises(Boto::Job::Failed) { run_step(ChunkFixtures.step_class(chunk: 2), %w[a], transform:) }

          assert_equal :bad_item, error.code
        end

        def test_a_skipped_write_of_a_bad_item_in_five_writes_the_other_four_in_one_save
          store = lambda do |chunk|
            raise ProbeError, "bad" if chunk.include?("bad")

            @written.concat(chunk)
          end
          step_class = ChunkFixtures.step_class(chunk: 5) { skip_on ProbeError, limit: 5 }
          run_step(step_class, %w[a b bad c d], store:)

          assert_equal %w[a b c d], @written
          assert_equal 1, @steps.saves.size
          assert_equal({ read_count: 5, filtered_count: 0, skipped_count: 1, written_count: 4, retry_count: 0 },
                       saved_counters.first)
        end

        def test_a_chunk_of_one_bad_item_is_skipped_without_rewriting
          store_calls = 0
          store = lambda do |chunk|
            store_calls += 1
            raise ProbeError, "bad" if chunk.include?("bad")
          end
          step_class = ChunkFixtures.step_class(chunk: 1) { skip_on ProbeError, limit: 5 }
          run_step(step_class, %w[bad], store:)

          assert_equal 1, store_calls
          assert_equal 1, @steps.saves.last[:skipped_count]
        end

        def test_the_skip_limit_admits_the_limit_and_refuses_one_more_without_saving_the_chunk
          transform = lambda do |item|
            raise ProbeError, item if item.start_with?("bad")

            item
          end
          step_class = ChunkFixtures.step_class(chunk: 4) { skip_on ProbeError, limit: 2 }

          run_step(step_class, %w[a bad1 bad2], transform:)
          assert_equal %w[a], @written
          error = assert_raises(ProbeError) { run_step(step_class, %w[bad1 bad2 bad3 a], transform:) }
          assert_equal "bad3", error.message
          assert_equal %w[a], @written
        end

        def test_the_skips_of_an_earlier_run_count_toward_the_limit
          transform = lambda do |item|
            raise ProbeError, item if item == "bad"

            item
          end
          step_class = ChunkFixtures.step_class(chunk: 4) { skip_on ProbeError, limit: 2 }
          previous = ChunkFixtures.step_record(skipped_count: 1)

          assert_raises(ProbeError) { run_step(step_class, %w[bad bad a], transform:, step: previous) }
        end

        def test_a_write_that_skips_past_the_limit_ends_the_step_and_saves_nothing
          store = ->(chunk) { raise ProbeError, "bad" if chunk.include?("bad") }
          step_class = ChunkFixtures.step_class(chunk: 2) { skip_on ProbeError, limit: 1 }

          assert_raises(ProbeError) { run_step(step_class, %w[bad bad], store:) }
          assert_empty @steps.saves
        end

        def test_an_ownership_loss_is_never_retried_or_skipped
          store = ->(_chunk) { raise Boto::Jobs::OwnershipLost, "not owner" }
          step_class = ChunkFixtures.step_class(chunk: 2) do
            retry_on StandardError, attempts: 5
            skip_on StandardError, limit: 9
          end

          assert_raises(Boto::Jobs::OwnershipLost) { run_step(step_class, %w[a], store:) }
          assert_empty @sleeps
          assert_empty @steps.saves
        end

        def test_a_malformed_csv_row_and_a_changed_source_are_never_skipped
          step_class = ChunkFixtures.step_class(chunk: 2) do
            reader Class.new(ChunkFixtures::ArrayReader) { def read = raise(CSV::MalformedCSVError.new("bad", 1)) }
            skip_on StandardError, limit: 9
          end

          assert_raises(CSV::MalformedCSVError) { run_step(step_class, %w[a]) }
          changed = ChunkFixtures.step_class(chunk: 2) do
            reader Class.new(ChunkFixtures::ArrayReader) { def read = raise(Boto::Job::SourceChanged, "moved") }
            skip_on StandardError, limit: 9
          end
          assert_raises(Boto::Job::SourceChanged) { run_step(changed, %w[a]) }
        end

        def test_the_concurrent_items_keep_the_order_they_were_read_in
          delays = { "a" => 0.05, "b" => 0.01, "c" => 0.03, "d" => 0.0 }
          in_flight = 0
          peak = 0
          transform = lambda do |item|
            in_flight += 1
            peak = [peak, in_flight].max
            sleep(delays.fetch(item))
            in_flight -= 1
            item
          end
          step_class = ChunkFixtures.step_class(chunk: 4, concurrency: 2)

          Sync { run_step(step_class, %w[a b c d], transform:) }

          assert_equal %w[a b c d], @written
          assert_equal 2, peak
        end

        def test_without_a_scheduler_the_concurrent_items_run_in_order_one_at_a_time
          peak = 0
          in_flight = 0
          transform = lambda do |item|
            in_flight += 1
            peak = [peak, in_flight].max
            in_flight -= 1
            item
          end
          run_step(ChunkFixtures.step_class(chunk: 3, concurrency: 3), %w[a b c], transform:)

          assert_equal %w[a b c], @written
          assert_equal 1, peak
        end

        def test_the_error_raised_is_the_one_of_the_first_item_in_the_read_order
          transform = lambda do |item|
            raise ProbeError, item if item == "a"

            item
          end
          step_class = ChunkFixtures.step_class(chunk: 3, concurrency: 3)
          error = assert_raises(ProbeError) { Sync { run_step(step_class, %w[b a c], transform:) } }

          assert_equal "a", error.message
        end

        def test_a_failed_item_stops_the_other_workers_from_taking_more_items
          calls = []
          transform = lambda do |item|
            calls << item
            raise ProbeError, item if item == "a"

            item
          end
          step_class = ChunkFixtures.step_class(chunk: 5, concurrency: 2)

          assert_raises(ProbeError) { run_step(step_class, %w[a b c d e], transform:) }
          assert_equal %w[a], calls
        end

        def test_boto_concurrently_is_refused_inside_the_writer
          store = ->(_chunk) { Boto::Concurrency.run([-> { 1 }]) }

          assert_raises(Boto::Concurrency::TransactionError) { run_step(ChunkFixtures.step_class, %w[a], store:) }
        end

        def test_the_transaction_mark_is_restored_after_success_and_after_an_error
          marks = []
          store = ->(_chunk) { marks << Fiber[KEY] }
          run_step(ChunkFixtures.step_class(chunk: 2), %w[a], store:)

          assert_equal [true], marks
          assert_nil Fiber[KEY]
          assert_raises(ProbeError) do
            run_step(ChunkFixtures.step_class(chunk: 2), %w[a], store: ->(_chunk) { raise ProbeError })
          end
          assert_nil Fiber[KEY]
        end

        def test_a_test_transaction_mark_is_kept_inside_the_writer
          marks = []
          Fiber[KEY] = Boto::Concurrency::TEST_TRANSACTION
          run_step(ChunkFixtures.step_class(chunk: 2), %w[a], store: ->(_chunk) { marks << Fiber[KEY] })

          assert_equal [Boto::Concurrency::TEST_TRANSACTION], marks
          assert_equal Boto::Concurrency::TEST_TRANSACTION, Fiber[KEY]
        ensure
          Fiber[KEY] = nil
        end
      end
    end
  end
end
