# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # Writes a chunk and its checkpoint in one transaction, with the step's counters. When the chunk cannot be
      # written as a whole, a skippable failure isolates the bad item: each item then runs in its own savepoint.
      class ChunkWriter
        # An error raised once the writes were done: by the commit, or by an after_commit hook.
        LateFailure = Data.define(:error)

        def initialize(pool:, steps:, record:, writer:, handler:)
          @pool = pool
          @steps = steps
          @record = record
          @writer = writer
          @handler = handler
        end

        # Returns the StepRecord the chunk left behind. A late failure ends the step at once: the chunk may already be
        # in the database, so a retry or a skip could write it twice.
        def commit(step, items, checkpoint, tally)
          outcome = write(step, items, checkpoint, tally)
          raise outcome.error if outcome.is_a?(LateFailure)

          outcome
        end

        private

        def write(step, items, checkpoint, tally)
          @handler.attempt(tally) { transaction { save_chunk(step, items, checkpoint, tally) } }
        rescue StandardError => e
          raise unless @handler.skippable?(e)
          return isolate(step, items, checkpoint, tally) if items.size > 1

          @handler.skip(e, tally)
          transaction { save_chunk(step, [], checkpoint, tally) }
        end

        def save_chunk(step, items, checkpoint, tally)
          deliver(items)
          @steps.save(step, @record, checkpoint:, **tally.counters(items.size))
        end

        def isolate(step, items, checkpoint, tally)
          transaction do
            written = items.count { write_or_skip(it, tally) }
            @steps.save(step, @record, checkpoint:, **tally.counters(written))
          end
        end

        def write_or_skip(item, tally)
          @pool.transaction(savepoint: true) { deliver([item]) }
          true
        rescue StandardError => e
          @handler.skip(e, tally)
          false
        end

        def deliver(items)
          return if items.empty?

          result = @writer.write(items)
          return unless result.is_a?(Boto::Operation::Result) && result.failure?

          raise Boto::Job::Failed, result.failure
        end

        def transaction(&)
          written = false
          @pool.transaction { marked(&).tap { written = true } }
        rescue StandardError => e
          raise unless written

          LateFailure.new(error: e)
        end

        # The mark covers the block only: the commit and the after_commit hooks run after it is cleared, so a hook
        # can publish. A test transaction keeps its own mark.
        def marked
          previous = Fiber[Boto::Concurrency::TRANSACTION_KEY]
          Fiber[Boto::Concurrency::TRANSACTION_KEY] = previous == Boto::Concurrency::TEST_TRANSACTION ? previous : true
          yield
        ensure
          Fiber[Boto::Concurrency::TRANSACTION_KEY] = previous
        end
      end
    end
  end
end
