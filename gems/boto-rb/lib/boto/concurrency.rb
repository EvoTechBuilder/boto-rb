# frozen_string_literal: true

module Boto
  # Runs callables side by side on fibers when the thread has a fiber scheduler (Async), in order otherwise.
  # Results come back in the order of the callables, and the first error by that order is the one raised.
  module Concurrency
    TRANSACTION_KEY = :"boto.transaction"
    # The mark inside Boto::Repository.test_transaction: publish accepts it, concurrently refuses it.
    TEST_TRANSACTION = :test
    TRANSACTION_MESSAGE = "concurrently cannot run inside a repository transaction: " \
                          "the blocks would use other connections and write outside it"
    TIMEOUT_MESSAGE = "concurrently timed out after %<seconds>s seconds"
    CLOCK = Process::CLOCK_MONOTONIC

    class Timeout < StandardError; end
    class TransactionError < StandardError; end

    # error is nil when the callable returned value; a callable that raised has no value.
    Outcome = Data.define(:index, :value, :error)

    def self.run(callables, timeout: nil)
      raise TransactionError, TRANSACTION_MESSAGE if Fiber[TRANSACTION_KEY]
      return [] if callables.empty?
      return callables.map(&:call) unless Fiber.scheduler

      run_scheduled(callables, timeout)
    end

    def self.run_scheduled(callables, timeout)
      queue = Thread::Queue.new
      callables.each_with_index do |callable, index|
        Fiber.schedule { queue << outcome(index, callable) }
      end
      deadline = timeout && Process.clock_gettime(CLOCK) + timeout
      outcomes = Array.new(callables.size) { pop_outcome(queue, deadline, timeout) }
      unwrap(outcomes)
    end

    def self.outcome(index, callable)
      Outcome.new(index: index, value: callable.call, error: nil)
    rescue StandardError => error
      Outcome.new(index: index, value: nil, error: error)
    end

    # One deadline shared by all pops, so the total wait never exceeds timeout.
    def self.pop_outcome(queue, deadline, timeout)
      remaining = deadline && [deadline - Process.clock_gettime(CLOCK), 0].max
      queue.pop(timeout: remaining) || raise(Timeout, format(TIMEOUT_MESSAGE, seconds: timeout))
    end

    def self.unwrap(outcomes)
      sorted = outcomes.sort_by(&:index)
      failed = sorted.find(&:error)
      raise failed.error if failed

      sorted.map(&:value)
    end

    private_class_method :run_scheduled, :outcome, :pop_outcome, :unwrap
  end
end
