# frozen_string_literal: true

# Stands in for Boto::CLI::Server::WorkerPool where a test must not fork: runs the worker once, in this process.
class InlineWorkerPool
  INTERRUPT = "INT"
  DEFAULT_HANDLER = "DEFAULT"

  attr_reader :count, :timeout, :background, :background_count

  # The pools built by the factory are added to `pools`, so the test can check what the run asked for.
  def self.factory(pools = [])
    lambda do |count:, timeout:, err:|
      new(count: count, timeout: timeout, err: err).tap { |pool| pools << pool }
    end
  end

  def initialize(count:, timeout:, err:)
    @count = count
    @timeout = timeout
    @err = err
  end

  # Only the web block runs, here; the jobs callable is kept so the test can check what the run asked for.
  # The worker traps INT itself, so the handler of the test process is kept aside and put back.
  def run(background: nil, background_count: 0)
    @background = background
    @background_count = background_count
    previous = trap(INTERRUPT, DEFAULT_HANDLER)
    yield
  ensure
    trap(INTERRUPT, previous) if previous
  end
end
