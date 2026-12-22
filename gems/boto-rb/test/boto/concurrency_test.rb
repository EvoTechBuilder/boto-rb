# frozen_string_literal: true

require "test_helper"
require "async"

module Boto
  class ConcurrencyTest < Minitest::Test
    SHORT = 0.05
    TIMEOUT = 0.05
    OVER_TIMEOUT = 0.2

    def test_results_keep_the_order_of_the_callables
      results = Sync do
        Concurrency.run([lambda {
          sleep SHORT
          1
        }, -> { 2 }, -> { 3 }])
      end

      assert_equal [1, 2, 3], results
    end

    def test_without_scheduler_callables_run_in_sequence
      calls = []

      results = Concurrency.run([lambda {
        calls << 1
        :a
      }, lambda {
           calls << 2
           :b
         }])

      assert_equal [1, 2], calls
      assert_equal %i[a b], results
    end

    def test_with_scheduler_callables_run_in_parallel
      steps = []
      callable = lambda do
        steps << :started
        sleep SHORT
        steps << :finished
      end

      Sync { Concurrency.run([callable, callable]) }

      # The order, not the elapsed time: a busy machine makes both slow, never sequential.
      assert_equal %i[started started finished finished], steps
    end

    def test_first_error_by_order_wins_even_when_a_later_block_fails_first
      error = assert_raises(RuntimeError) do
        Sync do
          Concurrency.run([lambda {
            sleep SHORT
            raise "first"
          }, -> { raise "second" }])
        end
      end

      assert_equal "first", error.message
    end

    def test_error_waits_for_the_other_blocks
      finished = false

      assert_raises(RuntimeError) do
        Sync do
          Concurrency.run([-> { raise "boom" }, lambda {
            sleep SHORT
            finished = true
          }])
        end
      end

      assert finished
    end

    def test_timeout_raises_timeout_error
      assert_raises(Concurrency::Timeout) do
        Sync { Concurrency.run([-> { sleep OVER_TIMEOUT }], timeout: TIMEOUT) }
      end
    end

    def test_transaction_raises_transaction_error
      previous = Fiber[Concurrency::TRANSACTION_KEY]
      Fiber[Concurrency::TRANSACTION_KEY] = true

      assert_raises(Concurrency::TransactionError) { Concurrency.run([-> { 1 }]) }
    ensure
      Fiber[Concurrency::TRANSACTION_KEY] = previous
    end

    def test_test_transaction_still_raises_transaction_error
      previous = Fiber[Concurrency::TRANSACTION_KEY]
      Fiber[Concurrency::TRANSACTION_KEY] = Concurrency::TEST_TRANSACTION

      assert_raises(Concurrency::TransactionError) { Concurrency.run([-> { 1 }]) }
    ensure
      Fiber[Concurrency::TRANSACTION_KEY] = previous
    end

    def test_empty_list_returns_empty_array
      assert_equal [], Concurrency.run([])
    end

    def test_boto_concurrently_delegates_to_run
      assert_equal [1, 2], Boto.concurrently(-> { 1 }, -> { 2 })
    end

    def test_boto_concurrently_passes_timeout_through
      assert_raises(Concurrency::Timeout) do
        Sync { Boto.concurrently(-> { sleep OVER_TIMEOUT }, timeout: TIMEOUT) }
      end
    end
  end
end
