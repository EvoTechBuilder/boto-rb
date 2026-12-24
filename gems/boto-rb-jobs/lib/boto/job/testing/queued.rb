# frozen_string_literal: true

require "json"

module Boto
  class Job
    module Testing
      # The queued rows of every project, read as the queue reads them. A row whose job class is not loaded cannot run,
      # so it is not listed.
      module Queued
        Entry = Data.define(:job, :params, :queue, :priority, :run_at, :again)

        SQL = "SELECT #{Boto::Jobs::Record::COLUMNS.join(', ')} FROM boto_jobs WHERE status = 'queued' " \
              "ORDER BY priority, run_at, id".freeze

        module_function

        def call(job = nil)
          entries = Projects.all.flat_map { entries_of(it) }
          job ? entries.select { it.job == job } : entries
        end

        def entries_of(project)
          columns, rows = project.pool.select_with_columns(SQL)
          rows.filter_map { |row| entry(project, Boto::Jobs::Record.from_row(columns, row)) }
        end

        def entry(project, record)
          job = project.plugin.registry.fetch(record.job)
          return unless job

          params = job.job_params.load(JSON.parse(record.params), job: record.job)
          Entry.new(job:, params:, queue: record.queue.to_sym, priority: record.priority,
                    run_at: Time.at(record.run_at), again: record.again)
        end
      end
    end
  end
end
