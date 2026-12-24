# frozen_string_literal: true

module Boto
  module CLI
    module Jobs
      # Prints the data the console returns. Times are in the application's zone, and no param value reaches the output.
      class Formatter
        TIME_FORMAT = "%Y-%m-%d %H:%M:%S"
        NONE = "-"
        COLUMN_GAP = "  "
        LIST_HEADERS = %w[ID JOB QUEUE STATUS ATTEMPTS AT].freeze
        STEP_HEADERS = %w[STEP STATUS READ FILTERED SKIPPED WRITTEN RETRIES].freeze
        SIGNAL_NAMES = { int: "INT", term: "TERM" }.freeze
        SIGNAL_CODES = { int: 130, term: 143 }.freeze
        SUCCESS_STATUSES = %i[completed already_completed already_running].freeze
        FAILED_MESSAGES = {
          failed: "failed", retried: "failed; the API will run it again", discarded: "failed and was discarded",
          lost: "was taken over by another process; nothing was written"
        }.freeze
        SUCCESS_MESSAGES = { completed: "completed",
                             already_completed: "is already completed; nothing ran (use --again to run it again)",
                             already_running: "is running in another process; nothing ran" }.freeze

        def initialize(out)
          @out = out
        end

        def list(rows)
          return @out.puts("no jobs") if rows.empty?

          table(LIST_HEADERS, rows.map { [it.id, it.job, it.queue, it.status, it.attempts, time(it.time)] })
        end

        def detail(detail)
          @out.puts("job #{detail.id}  #{detail.job}  (queue #{detail.queue})")
          detail_lines(detail).each { @out.puts(it) }
          table(STEP_HEADERS, detail.steps.map { step_cells(it) }) if detail.steps.any?
        end

        def requeued(id) = @out.puts("job #{id} is back in the queue, ready now")

        # Returns the exit code of `boto job run`.
        def run(result)
          @out.puts(run_line(result))
          exit_code(result)
        end

        def pruned(count)
          @out.puts("#{count} completed batch #{count == 1 ? 'instance' : 'instances'} deleted, with their steps")
          @out.puts("a deleted batch can run again with the same params") if count.positive?
        end

        private

        def table(headers, rows)
          lines = [headers, *rows].map { |row| row.map(&:to_s) }
          widths = headers.each_index.map { |index| lines.map { it[index].size }.max }
          lines.each do |row|
            cells = row.each_with_index.map { |cell, index| cell.ljust(widths[index]) }
            @out.puts(cells.join(COLUMN_GAP).rstrip)
          end
        end

        def detail_lines(detail)
          [
            "status:    #{detail.status}, attempts #{detail.attempts}, deaths #{detail.deaths}",
            "run at:    #{time(detail.run_at)}", "started:   #{time(detail.started_at)}",
            "finished:  #{time(detail.finished_at)}", "params:    #{detail.param_names.join(', ')}",
            *error_lines(detail.error), *instance_lines(detail.instance)
          ]
        end

        def error_lines(error)
          return [] unless error

          ["error:     #{error.class_name}#{" code=#{error.code}" if error.code} at #{error.location || NONE}"]
        end

        def instance_lines(instance)
          return [] unless instance

          ["instance:  #{instance.id} (#{instance.status}, run #{instance.run}, " \
           "finished #{time(instance.finished_at)})"]
        end

        def step_cells(step)
          [step.name, step.status, step.read_count, step.filtered_count, step.skipped_count, step.written_count,
           step.retry_count]
        end

        def run_line(result)
          prefix = "job #{result.record.id} (#{result.record.job})"
          return "#{prefix} stopped by #{SIGNAL_NAMES.fetch(result.signal)}, back in the queue" if stopped?(result)
          return "#{prefix} #{FAILED_MESSAGES.fetch(result.status)}#{error_suffix(result.error)}" if failed?(result)

          "#{prefix} #{SUCCESS_MESSAGES.fetch(result.status)}"
        end

        def error_suffix(error)
          return "" unless error

          " (#{error.error_class}#{" at #{error.location}" if error.location})"
        end

        def stopped?(result) = result.status == :released && !result.signal.nil?

        def failed?(result) = FAILED_MESSAGES.key?(result.status)

        def exit_code(result)
          return SIGNAL_CODES.fetch(result.signal) if stopped?(result)
          return Command::SUCCESS if SUCCESS_STATUSES.include?(result.status)

          Command::FAILURE
        end

        def time(seconds)
          return NONE if seconds.nil?

          Boto::TimeZone.application.at(Time.at(seconds)).strftime(TIME_FORMAT)
        end
      end
    end
  end
end
