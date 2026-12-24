# frozen_string_literal: true

# Batch jobs for the batch tests. Two steps read fixed items and write them to the batch_probe table; `writes` keeps
# each committed chunk in order. The hook runs at each point of a chunk (:before_write, :after_write, :tasklet), so a
# test can fail, crash, stop or steal the job there. Call reset before each test.
module BatchTestJobs
  LOAD_ITEMS = %w[a b c d e].freeze
  PUBLISH_ITEMS = %w[p q].freeze
  TABLE = :batch_probe

  class ProbeError < StandardError; end

  # The process dies: an Exception, so the rescues of the batch let it through without writing anything.
  class Died < Exception; end # rubocop:disable Lint/InheritException

  class << self
    attr_accessor :pool, :hook
    attr_reader :writes

    def reset
      @pool = nil
      @hook = ->(_point, _items) {}
      @writes = []
    end

    def hit(point, items = nil) = hook.call(point, items)

    def record_write(items) = @writes << items.dup
  end
  reset

  class ProbeReader < Boto::Job::ItemReader
    def open(checkpoint)
      @at = checkpoint ? checkpoint.fetch("at") : 0
    end

    def read
      item = self.class::ITEMS[@at]
      @at += 1 unless item.nil?
      item
    end

    def checkpoint = { "at" => @at }
  end

  class LoadReader < ProbeReader
    ITEMS = LOAD_ITEMS
  end

  class PublishReader < ProbeReader
    ITEMS = PUBLISH_ITEMS
  end

  class ProbeWriter < Boto::Job::ItemWriter
    def write(items)
      BatchTestJobs.hit(:before_write, items)
      items.each { JobDatabases.insert(BatchTestJobs.pool, TABLE, { name: it }) }
      BatchTestJobs.record_write(items)
      BatchTestJobs.hit(:after_write, items)
      nil
    end
  end

  class LoadStep < Boto::Job::Step
    chunk 2
    reader LoadReader
    writer ProbeWriter
  end

  class PublishStep < Boto::Job::Step
    chunk 1
    reader PublishReader
    writer ProbeWriter
  end

  class NotifyTasklet < Boto::Job::Tasklet
    def call = BatchTestJobs.hit(:tasklet)
  end

  # Two steps; the Load step can be started again when a finished instance is resumed.
  class Pair < Boto::Job
    param :day, String
    param :note, String, identifying: false, required: false

    step LoadStep
    step PublishStep
  end

  class Restartable < Boto::Job
    param :day, String

    step LoadStep, allow_start_if_complete: true
    step PublishStep
  end

  class Retrying < Boto::Job
    param :day, String

    retry_on ProbeError, attempts: 3, wait: 1
    step LoadStep
    step PublishStep
  end

  class Notifying < Boto::Job
    param :day, String

    step NotifyTasklet
  end
end
