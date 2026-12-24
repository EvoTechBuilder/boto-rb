# frozen_string_literal: true

require "json"

module Boto
  module Jobs
    # What `boto job` does with a project's queue. Each method returns data and the CLI formats it. A refused request
    # raises Refused with a message that names no param value.
    class Console
      STATUSES = %w[queued running completed failed discarded].freeze
      DEFAULT_LIMIT = 20
      DETAIL_FIELDS = %i[id job queue status attempts deaths run_at started_at finished_at].freeze

      class Refused < StandardError; end
      Row = Data.define(:id, :job, :queue, :status, :attempts, :time)
      JobError = Data.define(:class_name, :code, :location)
      Instance = Data.define(:id, :status, :run, :created_at, :finished_at)
      Step = Data.define(:name, :status, :read_count, :filtered_count, :skipped_count, :written_count, :retry_count)
      Detail = Data.define(:id, :job, :queue, :status, :attempts, :deaths, :run_at, :started_at, :finished_at, :error,
                           :param_names, :instance, :steps)

      def initialize(pool:, queue:, registry:, monitor: Monitor.new)
        @pool = pool
        @queue = queue
        @registry = registry
        @monitor = monitor
        @history = History.new(pool)
      end

      def prepare = Schema.apply(@pool)

      def jobs(status: nil, job: nil, limit: DEFAULT_LIMIT)
        refuse_status!(status)
        name = job && fetch_job(job).name
        @history.job_rows(status:, job: name, limit:).map { row_from(it) }
      end

      def detail(id)
        row = @history.job_row(id) or raise Refused, "no job with id #{id}"
        instance = instance_of(row[:instance_id])
        Detail.new(**row.slice(*DETAIL_FIELDS), error: error_of(row), instance:, steps: steps_of(instance),
                                                param_names: param_names(row[:params]))
      end

      # Only a failed job goes back, and it goes at once with its attempts counted again.
      def requeue(id)
        return :retried if @queue.retry_failed(id)

        status = @history.job_row(id)&.fetch(:status) or raise Refused, "no job with id #{id}"
        raise Refused, "job #{id} is #{status}, not failed"
      end

      # Runs the job now, in this process; the interrupt is asked while it runs.
      def run(name, params: {}, again: false, interrupt: -> {})
        job = fetch_job(name)
        refuse_again!(job, again)
        values = coerce(job, params)
        record = @queue.enqueue_running(job: job.name, params: JSON.generate(job.job_params.dump(values)),
                                        queue: job.queue.to_s, again:)
        ManualRun.new(pool: @pool, queue: @queue, registry: @registry, interrupt:, monitor: @monitor).call(record)
      end

      # Returns how many completed batch instances were deleted.
      def prune(older_than:) = Batch::Prune.new(@pool, clock: DatabaseClock.new(@pool)).call(older_than:)

      private

      def fetch_job(name)
        @registry.jobs.find { it.name == name || short_name(it) == name } or raise Refused, unknown_job(name)
      end

      def short_name(job) = job.name.split("::").last.gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase

      def unknown_job(name) = "unknown job \"#{name}\"; jobs: #{@registry.jobs.map { short_name(it) }.join(', ')}"

      def refuse_status!(status)
        return if status.nil? || STATUSES.include?(status)

        raise Refused, "unknown status \"#{status}\"; statuses: #{STATUSES.join(', ')}"
      end

      def refuse_again!(job, again)
        raise Refused, "again only applies to a job with steps" if again && !job.batch?
      end

      def coerce(job, params)
        job.job_params.coerce_text(params, job: job.name)
      rescue Boto::Job::InvalidParams => e
        raise Refused, e.message
      end

      def row_from(row)
        Row.new(id: row[:id], job: row[:job], queue: row[:queue], status: row[:status], attempts: row[:attempts],
                time: row[:finished_at] || row[:run_at])
      end

      def error_of(row)
        return unless row[:error_class]

        JobError.new(class_name: row[:error_class], code: row[:error_code], location: row[:error_location])
      end

      # The names only: the values of a param may be a secret.
      def param_names(params_json) = JSON.parse(params_json).keys

      def instance_of(instance_id)
        row = @history.instance_row(instance_id) if instance_id
        row && Instance.new(**row.slice(*Instance.members))
      end

      def steps_of(instance)
        return [] unless instance

        @history.step_rows(instance.id, instance.run).map { Step.new(**it.slice(*Step.members)) }
      end
    end
  end
end
