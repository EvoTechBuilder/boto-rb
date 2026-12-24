# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # Reads one chunk, outside any transaction. A read the step skips takes no place in the chunk.
      class ChunkReader
        Chunk = Data.define(:items, :checkpoint, :ended)

        def initialize(reader:, size:, handler:)
          @reader = reader
          @size = size
          @handler = handler
        end

        # `checkpoint` is what the chunk keeps when it reads no item. `ended` is true once the reader has no more items.
        def fill(checkpoint, tally)
          items = []
          until items.size == @size
            item = next_item(tally)
            return Chunk.new(items:, checkpoint:, ended: true) if item.nil?

            items << item
            tally.read_item
            checkpoint = @reader.checkpoint
          end
          Chunk.new(items:, checkpoint:, ended: false)
        end

        private

        def next_item(tally)
          loop do
            return @handler.attempt(tally) { @reader.read }
          rescue StandardError => e
            @handler.skip(e, tally)
          end
        end
      end
    end
  end
end
