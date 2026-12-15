# frozen_string_literal: true

require "async"
require "async/barrier"

module OrmBench
  # Runs N workers at once and waits for all. :fiber (default) is the model boto-rb-data is built for: one Async
  # task per worker, IO yields to the reactor. :thread runs one Thread per worker.
  module Workers
    MODES = %i[fiber thread].freeze

    module_function

    # The extra blocks run beside the workers (the sustained sampler) and stop with them.
    def run(count, mode, extras: [], &worker)
      case mode
      when :fiber then run_fibers(count, extras, &worker)
      when :thread then run_threads(count, extras, &worker)
      else raise ArgumentError, "concurrency must be one of #{MODES.join(', ')}"
      end
    end

    def run_fibers(count, extras, &)
      Sync do |task|
        barrier = Async::Barrier.new
        count.times { |index| barrier.async { yield(index) } }
        side = extras.map { |extra| task.async { extra.call } }
        barrier.wait
        side.each(&:wait)
      end
    end

    def run_threads(count, extras, &)
      threads = Array.new(count) { |index| Thread.new { yield(index) } }
      side = extras.map { |extra| Thread.new { extra.call } }
      (threads + side).each(&:join)
    end
  end
end
