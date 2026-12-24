# frozen_string_literal: true

module Boto
  class Job
    module Testing
      # Enqueues the run of a scheduled job at its slot, the way the Scheduler does. The slot must be exactly the time
      # given: a time when the job does not run raises with the next time it does.
      class ScheduleTravel
        MISSING_SCHEDULE = "%<job>s has no schedule"
        NOT_DUE = "%<job>s does not run at %<time>s; its next run is at %<next>s"
        NO_NEXT_RUN = "none"

        def initialize(job, to:)
          @job = job
          @time = to.to_time
        end

        def call
          schedule = schedule_of
          raise ScheduleError, not_due(schedule) unless schedule.last_before(@time) == @time

          @job.enqueue_now(@job.scheduled_params(schedule.zone.at(@time)), **enqueue_options)
        end

        private

        def schedule_of
          raise ScheduleError, format(MISSING_SCHEDULE, job: @job.name) if @job.schedule_declaration.nil?

          plugin.schedules.fetch(@job)
        end

        def plugin
          plugin = @job.project_app.plugin(:jobs)
          raise Boto::Jobs::Error, Boto::Job::Enqueuing::NO_PLUGIN_MESSAGE unless plugin

          plugin
        end

        def not_due(schedule)
          following = schedule.next_after(@time)
          format(NOT_DUE, job: @job.name, time: @time, next: following || NO_NEXT_RUN)
        end

        # The slot is the time itself, so a repeat of it is taken: enqueue_now returns nil for it.
        def enqueue_options
          { queue: @job.queue, priority: Boto::Job::Enqueuing::DEFAULT_PRIORITY, wait: Boto::Job::Enqueuing::NO_WAIT,
            run_at: nil, scheduled_for: @time.to_i }
        end
      end
    end
  end
end
