# frozen_string_literal: true

# Job classes for the runner tests, under RunnerTestJobs so a Registry of that namespace lists them. Each test sets
# RunnerTestJobs.hook; each class calls it with its own name, so a test can hold one class and let the others run.
module RunnerTestJobs
  class TestError < StandardError; end

  class << self
    attr_accessor :hook

    def reset = @hook = ->(_name) {}

    def run_hook(name) = hook.call(name)
  end

  reset

  class Quick < Boto::Job
    def perform(**) = RunnerTestJobs.run_hook(:quick)
  end

  class Batch < Boto::Job
    queue :batch

    def perform(**) = RunnerTestJobs.run_hook(:batch)
  end

  class Retrying < Boto::Job
    # Long enough for a test to see the wait: the clock of the database counts whole seconds.
    retry_on TestError, attempts: 3, wait: 60

    def perform(**) = RunnerTestJobs.run_hook(:retrying)
  end
end
