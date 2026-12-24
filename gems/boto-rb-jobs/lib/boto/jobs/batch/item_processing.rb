# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # Runs the processor over one chunk, outside any transaction, and keeps the items it returns in the order they
      # were read. Up to `concurrency` items run side by side; once one fails, no further item is started.
      class ItemProcessing
        def initialize(processor:, concurrency:, handler:, tally:)
          @processor = processor
          @concurrency = concurrency
          @handler = handler
          @tally = tally
        end

        # Returns the items to write. Without a processor, the items pass through.
        def call(items)
          return items if @processor.nil?

          @items = items
          @results = Array.new(items.size)
          @errors = {}
          @next_index = 0
          run_workers
          raise_first_error
          @results.compact
        end

        private

        def workers = [@concurrency, @items.size].min

        # One worker needs no fiber, and a test transaction refuses Concurrency.run: there the items run one by one.
        def run_workers
          return pull if workers <= 1 || in_test_transaction?

          Boto::Concurrency.run(Array.new(workers) { -> { pull } })
        end

        def in_test_transaction?
          Fiber[Boto::Concurrency::TRANSACTION_KEY] == Boto::Concurrency::TEST_TRANSACTION
        end

        def pull
          loop do
            index = claim
            return if index.nil?

            @results[index] = process_item(@items[index])
          rescue StandardError => e
            @errors[index] = e
          end
        end

        # The next index to process, or nil when all are claimed or a failure has stopped the run.
        def claim
          return if @next_index == @items.size || @errors.any?

          @next_index += 1
          @next_index - 1
        end

        def process_item(item)
          value = @handler.attempt(@tally) { transform(item) }
          @tally.filter_item if value.nil?
          value
        rescue StandardError => e
          @handler.skip(e, @tally)
          nil
        end

        # A failed Result becomes a Failed, so retry_on and skip_on match it by its code.
        def transform(item)
          result = @processor.process(item)
          return result unless result.is_a?(Boto::Operation::Result)
          raise Boto::Job::Failed, result.failure if result.failure?

          result.value
        end

        # The failure of the first item in the order they were read, the one a sequential run would raise.
        def raise_first_error
          _index, error = @errors.min_by { |index, _error| index }
          raise error if error
        end
      end
    end
  end
end
