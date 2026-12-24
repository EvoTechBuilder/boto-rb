# frozen_string_literal: true

require "boto/jobs"

# Fixtures for the chunk runner tests: an array reader, a processor and a writer that hand their work to lambdas in the
# params, a crash plan that stops the run at a named point, and fakes for the tests that need no database.
module ChunkFixtures
  # The process dies: an Exception, so no rescue of StandardError on the way out catches it.
  class Crash < Exception; end # rubocop:disable Lint/InheritException
  class TransientError < StandardError; end
  class ProbeError < StandardError; end

  # Raises Crash on the `nth` hit of `point`.
  class CrashPlan
    def initialize(point = nil, nth: 1)
      @point = point
      @nth = nth
      @hits = 0
    end

    def hit(name)
      return unless name == @point

      @hits += 1
      raise Crash, name.to_s if @hits == @nth
    end
  end

  NO_CRASH = CrashPlan.new.freeze
  IDENTITY = ->(value) { value }.freeze

  # The params of a step run. `store` receives each chunk, `transform` each item.
  def self.params(items:, store: ->(_chunk) {}, plan: NO_CRASH, **extra)
    { items:, store:, plan:, **extra }
  end

  class ArrayReader < Boto::Job::ItemReader
    def open(checkpoint)
      @at = checkpoint ? checkpoint.fetch("at") : 0
    end

    def read
      params[:plan].hit(:read)
      item = params[:items][@at]
      @at += 1 unless item.nil?
      item
    end

    def checkpoint = { "at" => @at }
  end

  class ProbeProcessor < Boto::Job::ItemProcessor
    def process(item)
      params[:plan].hit(:process)
      params.fetch(:transform, IDENTITY).call(item)
    end
  end

  class ProbeWriter < Boto::Job::ItemWriter
    def write(items)
      params[:plan].hit(:before_write)
      params[:store].call(items)
      params[:plan].hit(:after_write)
      nil
    end
  end

  # The step class the tests run: array reader, probe processor and writer, with the given chunk size and rules.
  def self.step_class(chunk: 2, concurrency: 1, processor: true, &settings)
    Class.new(Boto::Job::Step) do
      reader ArrayReader
      writer ProbeWriter
      self.processor(ProbeProcessor) if processor
      self.chunk(chunk, concurrency:)
      class_eval(&settings) if settings
    end
  end

  def self.step_record(**)
    Boto::Jobs::Batch::StepRecord.new(
      id: 1, instance_id: 1, run: 1, name: "load", position: 1, status: "running", read_count: 0, filtered_count: 0,
      skipped_count: 0, written_count: 0, retry_count: 0, checkpoint: nil, **
    )
  end

  # Stands in for Batch::StepRecords: keeps every save and returns the step with the new values.
  class FakeSteps
    attr_reader :saves

    def initialize
      @saves = []
    end

    def save(step, _record, checkpoint:, **counters)
      @saves << { checkpoint:, **counters }
      step.with(checkpoint:, **counters)
    end
  end

  # Stands in for the pool: knows whether a transaction is open, and runs nothing in the database.
  class FakePool
    attr_reader :depth

    def initialize
      @depth = 0
    end

    def transaction(**)
      @depth += 1
      yield
    ensure
      @depth -= 1
    end
  end
end
