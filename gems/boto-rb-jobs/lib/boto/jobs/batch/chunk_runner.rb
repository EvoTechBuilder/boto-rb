# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # Runs one step in chunks: reads, processes and writes each chunk, and commits its data and checkpoint together.
      # A crash between two chunks repeats nothing; a crash inside a chunk leaves nothing of it behind.
      class ChunkRunner
        ChunkResult = Data.define(:status, :step)

        def initialize(pool:, steps:, record:, params:, stop: -> { false }, sleeper: ->(seconds) { sleep(seconds) })
          @pool = pool
          @steps = steps
          @record = record
          @params = params
          @stop = stop
          @sleeper = sleeper
        end

        # Raises the error that ends the step as it was raised; the caller records the failure.
        def call(step_class, step)
          reader = step_class.reader.new(@params)
          begin
            reader.open(step.checkpoint)
            run_chunks(step_class, reader, step)
          ensure
            reader.close
          end
        end

        private

        def run_chunks(step_class, reader, step)
          handler = handler_for(step_class)
          chunks = ChunkReader.new(reader:, size: step_class.chunk_size, handler:)
          processor = step_class.processor&.new(@params)
          writer = chunk_writer(step_class, handler)
          loop do
            tally = Tally.new(step)
            chunk = chunks.fill(step.checkpoint, tally)
            return ChunkResult.new(status: :finished, step:) if tally.empty?

            items = process(step_class, processor, handler, chunk, tally)
            step = writer.commit(step, items, chunk.checkpoint, tally)
            return ChunkResult.new(status: :finished, step:) if chunk.ended
            return ChunkResult.new(status: :stopped, step:) if @stop.call
          end
        end

        def handler_for(step_class)
          policy = FaultPolicy.new(error_policy: step_class.error_policy, skip_policy: step_class.skip_policy)
          FaultHandler.new(policy:, sleeper: @sleeper)
        end

        def chunk_writer(step_class, handler)
          ChunkWriter.new(pool: @pool, steps: @steps, record: @record, writer: step_class.writer.new(@params), handler:)
        end

        def process(step_class, processor, handler, chunk, tally)
          ItemProcessing.new(processor:, concurrency: step_class.concurrency, handler:, tally:).call(chunk.items)
        end
      end
    end
  end
end
