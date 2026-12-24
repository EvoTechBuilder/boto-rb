# frozen_string_literal: true

module Boto
  class Job
    # One step of a batch: a reader, an optional processor and a writer, run in chunks. Declared at class level.
    class Step
      DEFAULT_CHUNK_SIZE = 500
      DEFAULT_CONCURRENCY = 1

      class << self
        attr_reader :skip_policy

        def chunk(size, concurrency: DEFAULT_CONCURRENCY)
          raise ArgumentError, "chunk must be an Integer >= 1" unless positive_integer?(size)
          raise ArgumentError, "concurrency must be an Integer >= 1" unless positive_integer?(concurrency)

          @chunk_size = size
          @concurrency = concurrency
        end

        def chunk_size = @chunk_size || DEFAULT_CHUNK_SIZE

        def concurrency = @concurrency || DEFAULT_CONCURRENCY

        def reader(klass = nil)
          return @reader if klass.nil?

          @reader = klass
        end

        def processor(klass = nil)
          return @processor if klass.nil?

          @processor = klass
        end

        def writer(klass = nil)
          return @writer if klass.nil?

          @writer = klass
        end

        def retry_on(*targets, attempts:, wait: ErrorPolicy::DEFAULT_WAIT)
          @error_policy = error_policy.retry_on(*targets, attempts:, wait:)
        end

        def error_policy = @error_policy ||= ErrorPolicy.new

        def skip_on(*targets, limit:)
          raise ArgumentError, "a step takes one skip_on" if @skip_policy

          @skip_policy = SkipPolicy.new(targets, limit)
        end

        def validate!
          raise InvalidStep, "#{self}: reader is required" if reader.nil?
          raise InvalidStep, "#{self}: writer is required" if writer.nil?

          check_kind!(:reader, reader, ItemReader)
          check_kind!(:processor, processor, ItemProcessor) unless processor.nil?
          check_kind!(:writer, writer, ItemWriter)
        end

        def inherited(subclass)
          super
          subclass.copy_settings_from(self)
        end

        protected

        def copy_settings_from(parent)
          @chunk_size = parent.chunk_size
          @concurrency = parent.concurrency
          @reader = parent.reader
          @processor = parent.processor
          @writer = parent.writer
          @error_policy = parent.error_policy
          @skip_policy = parent.skip_policy
        end

        private

        def positive_integer?(value) = value.is_a?(Integer) && value >= 1

        def check_kind!(part, klass, base)
          return if klass.is_a?(Class) && klass <= base

          raise InvalidStep, "#{self}: #{part} must be a #{base}"
        end
      end
    end
  end
end
