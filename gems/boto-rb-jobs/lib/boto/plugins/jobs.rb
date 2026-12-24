# frozen_string_literal: true

module Boto
  module Plugins
    # The :jobs plugin: the project's queue in its database, its schedules, and the boot checks of its job classes.
    # No #call: jobs are not requests, so the plugin stays out of the request stack.
    class Jobs < Boto::Plugin
      NO_DATABASE_MESSAGE = "jobs: needs config/database.yml in the project"
      UNDECLARED_QUEUE_MESSAGE = "%<job>s uses queue %<queue>s, which is not in queues: (declared: %<declared>s)"

      TEST_ENV = "test"

      attr_reader :registry, :schedules

      def attach(app)
        @app = app
        @namespace = Object.const_get(app.title)
        @registry = Boto::Jobs::Registry.new(@namespace)
        registry.jobs.each { validate_job!(it) }
        @schedules = build_schedules
        include_storage_helpers
      end

      def queues = options.queues

      def processes = options.processes

      def schedule? = options.schedule?

      def panel_actions? = options.panel_actions?

      # Built on first use, not at start: the :database plugin starts after this one.
      def queue
        @queue ||= Boto::Jobs::Queue.new(Boto::Database::Connections.for(@namespace))
      end

      # In the test environment nothing runs the jobs, so nothing else would create the tables that perform_later needs.
      def start
        create_tables if env_name == TEST_ENV
      end

      # Dropped, so the next use takes the pool of the database as it is after a restart.
      def stop
        @queue = nil
      end

      # The operations of `boto job`, on the project's queue and registry.
      def console
        Boto::Jobs::Console.new(pool: Boto::Database::Connections.for(@namespace), queue:, registry:,
                                monitor: job_monitor)
      end

      def runner(output: $stderr)
        pool = Boto::Database::Connections.for(@namespace)
        Boto::Jobs::Runner.new(pool:, queue:, registry:, queues:, scheduler: scheduler(pool, output), output:,
                               monitor: job_monitor)
      end

      # What the jobs say in the telemetry's `jobs` key, found by duck typing. Built on first use: the telemetry may
      # start before the database plugin, so the pool is looked up at each picture, not here.
      def job_monitor
        @job_monitor ||= Boto::Jobs::Monitor.new(snapshot: snapshot_reader, panel_actions: panel_actions?,
                                                 actions: panel_actions)
      end

      # The queue is read at each action, not here: the plugin drops it at stop.
      def panel_actions
        Boto::Jobs::PanelActions.new(queue: -> { queue }, batch_jobs: batch_job_names, enabled: panel_actions?)
      end

      private

      attr_reader :options

      # On a connection of its own: the :database plugin starts after this one.
      def create_tables
        pool = @app.plugins.grep(Boto::Plugins::Database).first.open_connection
        Boto::Jobs::Schema.apply(pool)
      ensure
        pool&.disconnect
      end

      def snapshot_reader
        Boto::Jobs::Monitor::Snapshot.new(
          pool: -> { Boto::Database::Connections.for(@namespace) }, queues: queues.keys.map(&:to_s), schedules:,
          batch_names: batch_job_names
        )
      end

      def batch_job_names = registry.jobs.select(&:batch?).map(&:name)

      def scheduler(pool, output)
        return unless schedule? && !schedules.empty?

        Boto::Jobs::Scheduler.new(pool:, schedules:, output:)
      end

      def configure(queues: Boto::Jobs::Options::DEFAULT_QUEUES,
                    processes: Boto::Jobs::Options::DEFAULT_PROCESSES, schedule: true, panel_actions: nil)
        raise ArgumentError, NO_DATABASE_MESSAGE unless database_config?

        @options = Boto::Jobs::Options.new(queues:, processes:, schedule:, panel_actions:, development: development?)
      end

      def database_config?
        project_dir && File.file?(File.join(project_dir, Boto::Database::ConfigFile::RELATIVE_PATH))
      end

      def validate_job!(job)
        job.validate!
        return if queues.key?(job.queue)

        raise Boto::Job::InvalidJob, format(UNDECLARED_QUEUE_MESSAGE, job: job.name, queue: job.queue.inspect,
                                                                      declared: queues.keys.map(&:inspect).join(", "))
      end

      def build_schedules
        registry.jobs.filter_map { |job| [job, build_schedule(job)] if job.schedule_declaration }.to_h.freeze
      end

      def build_schedule(job)
        declaration = job.schedule_declaration
        Boto::Jobs::Schedule.build(zone: Boto::TimeZone.application, at: declaration.at, cron: declaration.cron)
      rescue Boto::Jobs::InvalidSchedule => e
        raise Boto::Jobs::InvalidSchedule, "#{job.name}: #{e.message}"
      end

      # Including the same module again does nothing, so a boot that repeats this is harmless.
      def include_storage_helpers
        return unless defined?(Boto::Storage::Helpers)

        [Boto::Job, Boto::Job::Tasklet, Boto::Job::ItemReader, Boto::Job::ItemProcessor, Boto::Job::ItemWriter]
          .each { it.include(Boto::Storage::Helpers) }
      end
    end
  end
end
