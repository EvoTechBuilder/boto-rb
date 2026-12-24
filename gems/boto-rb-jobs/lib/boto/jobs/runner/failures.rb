# frozen_string_literal: true

module Boto
  module Jobs
    class Runner
      # One line when a step of the loop starts failing with an error class, and one when it recovers. The same class
      # again is silent, so a database down for an hour writes two lines, not one per second.
      class Failures
        PREFIX = "[boto] jobs:"

        def initialize(output)
          @output = output
          @failing = {}
        end

        def guard(label)
          result = yield
          recovered(label)
          result
        rescue StandardError => e
          failed(label, e.class)
          nil
        end

        private

        def failed(label, error_class)
          return if @failing[label] == error_class

          @failing[label] = error_class
          @output.puts("#{PREFIX} #{label} failed: #{error_class}")
        end

        def recovered(label)
          return unless @failing.delete(label)

          @output.puts("#{PREFIX} #{label} recovered")
        end
      end
    end
  end
end
