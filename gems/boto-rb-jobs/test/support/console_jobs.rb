# frozen_string_literal: true

# Job classes for the console tests, under ConsoleTestJobs so a Registry of that namespace lists them. Each job calls
# ConsoleTestJobs.run_hook with its own name and params; a test sets the hook to see or delay the run.
module ConsoleTestJobs
  class Boom < StandardError; end

  class << self
    attr_accessor :hook

    def reset = @hook = ->(_name, _params) {}

    def run_hook(name, params) = hook.call(name, params)
  end

  reset

  class Quick < Boto::Job
    param :count, Integer, required: false
    param :tags, [String], required: false
    param :note, String, required: false

    def perform(**params) = ConsoleTestJobs.run_hook(:quick, params)
  end

  class Failing < Boto::Job
    def perform(**) = raise(Boom, "the message may carry data")
  end

  class StepOne < Boto::Job::Tasklet
    def call = ConsoleTestJobs.run_hook(:step, {})
  end

  class Batched < Boto::Job
    param :day, String

    step StepOne
  end
end
