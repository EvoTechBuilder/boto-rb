# frozen_string_literal: true

module Boto
  module Jobs
    class Executor
      # The one line written for each job that did not complete. Never the exception message or the params: both may
      # carry personal data, so only the class and the location of the error go out.
      class Report
        PREFIX = "[boto] job"

        def initialize(output)
          @output = output
        end

        def call(outcome, wait: nil)
          @output.puts("#{PREFIX} #{outcome.record.job} #{outcome.record.id} #{text(outcome, wait)}")
        end

        private

        def text(outcome, wait)
          case outcome.status
          when :failed then failure(outcome)
          when :retried then "#{failure(outcome)}; retrying in #{wait}s (attempt #{outcome.record.attempts})"
          when :discarded then "discarded"
          when :lost then "lost: another process took it over"
          when :released then "stopped: back to the queue"
          when :already_running then "another job is running this batch"
          end
        end

        def failure(outcome)
          info = outcome.error
          place = info.location ? " at #{info.location}" : ""
          "failed after #{format('%.2f', outcome.duration)}s: #{info.error_class}#{place}"
        end
      end
    end
  end
end
