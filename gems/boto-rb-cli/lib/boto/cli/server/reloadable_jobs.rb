# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # The background jobs of a development run, kept in step with the reloads: the runners stop before the boot is
      # shut down and start again on the reloaded apps. A watch task checks for changes every interval, so the jobs
      # pick up a change without a request. It has the BackgroundJobs interface the Server drains (run, stop).
      class ReloadableJobs
        CHECK_INTERVAL = 1
        STOP_TIMEOUT = 5

        # reloader is bound later (#bind): the reloader calls back into these jobs.
        def initialize(out:, interval: CHECK_INTERVAL, stop_timeout: STOP_TIMEOUT)
          @out = out
          @interval = interval
          @stop_timeout = stop_timeout
          @running = false
          @stopped = false
          @present = false
          @current = nil
          @watch = nil
          @prepared = []
        end

        # The jobs of the boot are prepared by the caller before the server runs, so they count as prepared here.
        def bind(reloader)
          @reloader = reloader
          @prepared = job_apps_by_port.keys
          self
        end

        # Called by the Server inside the reactor. The runners start here, not in #bind, so the boot is in place.
        def run
          @running = true
          start
        end

        # The Reloader's before_reload: the runners end (a job in flight gets the timeout) before the boot shuts down.
        def before_reload = stop_runners(timeout: @stop_timeout)

        # The Reloader's after_reload: the runners of the reloaded boot. Nothing starts before run or during a stop.
        def after_reload
          start if @running
        end

        # Same contract as BackgroundJobs#stop. A reload in progress ends whole; the runners stop after the watch.
        def stop(timeout:, interrupted: Server::NEVER)
          @stopped = true
          @watch&.wait
          stop_runners(timeout:, interrupted:)
        end

        private

        def start
          return if @stopped || @reloader.draining?

          jobs_by_port = job_apps_by_port
          prepare_new(jobs_by_port)
          @present = jobs_by_port.any?
          return unless @present

          start_runners(jobs_by_port.values)
          ensure_watch
        end

        def job_apps_by_port = @reloader.apps_by_port.select { |_port, app| BackgroundJobs.plugin_of(app) }

        # Only the apps that gained the plugin since the last start: the tables of the others already exist.
        def prepare_new(jobs_by_port)
          fresh = jobs_by_port.except(*@prepared).values
          BackgroundJobs.new(apps: fresh, out: @out).prepare
          @prepared = jobs_by_port.keys
        end

        # The run is a task of its own: the reload calls this inside the mutex, and BackgroundJobs#run blocks.
        # A stop that comes before the task starts leaves it out (the `equal?` check), so no runner outlives its boot.
        def start_runners(apps)
          jobs = BackgroundJobs.new(apps:, out: @out)
          @current = jobs
          Async::Task.current.reactor.async { jobs.run if @current.equal?(jobs) }
        end

        def stop_runners(timeout:, interrupted: Server::NEVER)
          jobs = @current
          @current = nil
          jobs&.stop(timeout:, interrupted:)
        end

        def ensure_watch
          return if @watch && !@watch.finished?

          @watch = Async::Task.current.reactor.async { watch }
        end

        # Ends by flag, not by task.stop: a stop in the middle of a reload would leave the solution half built.
        def watch
          loop do
            sleep @interval
            break if @stopped || !@present

            @reloader.check
          end
        end
      end
    end
  end
end
