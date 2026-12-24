# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # The counters of one chunk, added to the totals the step already saved. They reach the record only when the
      # chunk commits, through #counters.
      class Tally
        attr_reader :read, :filtered, :skipped, :retried

        def initialize(step)
          @step = step
          @read = 0
          @filtered = 0
          @skipped = 0
          @retried = 0
        end

        def read_item = @read += 1

        def filter_item = @filtered += 1

        def skip_item = @skipped += 1

        def retry_attempt = @retried += 1

        # A chunk that read nothing and skipped nothing has nothing to commit.
        def empty? = @read.zero? && @skipped.zero?

        # The skips the step has in total, if this chunk commits them.
        def skipped_total = @step.skipped_count + @skipped

        # The absolute counters the record keeps after the chunk, with `written` items written by it.
        def counters(written)
          {
            read_count: @step.read_count + @read,
            filtered_count: @step.filtered_count + @filtered,
            skipped_count: skipped_total,
            written_count: @step.written_count + written,
            retry_count: @step.retry_count + @retried
          }
        end
      end
    end
  end
end
