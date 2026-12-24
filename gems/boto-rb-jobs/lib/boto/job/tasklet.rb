# frozen_string_literal: true

module Boto
  class Job
    # A step of one task: runs once, with `call`, and returns a Result (or any value, which is a success).
    class Tasklet
      include BatchPart

      def call = must_implement(:call)
    end
  end
end
