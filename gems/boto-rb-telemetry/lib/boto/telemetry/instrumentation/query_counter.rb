# frozen_string_literal: true

module Boto
  module Telemetry
    module Instrumentation
      # Counts the statements of the running request by their normalized shape. The fiber storage points at the
      # request's env, and the counts live in the env: the fibers of `concurrently` inherit the same env, so their
      # statements count for the request too. The Hash is made by the first statement, so a request without SQL
      # allocates nothing here.
      module QueryCounter
        KEY = :boto_telemetry_queries
        COUNTS = "boto.telemetry.queries"

        module_function

        # Returns what was counting before, for finish to put back (a request served inside another one).
        def start(env)
          previous = Fiber[KEY]
          Fiber[KEY] = env
          previous
        end

        def running? = !Fiber[KEY].nil?

        def count(shape)
          env = Fiber[KEY]
          counts = env[COUNTS] ||= Hash.new(0)
          counts[shape] += 1
        end

        # Returns the counts of the request (nil when it ran no statement) and stops counting it.
        def finish(env, previous)
          Fiber[KEY] = previous
          env.delete(COUNTS)
        end
      end
    end
  end
end
