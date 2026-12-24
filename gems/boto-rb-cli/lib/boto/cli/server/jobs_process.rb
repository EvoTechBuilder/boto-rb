# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # The body of a jobs process, forked by the pool beside the web workers. It serves no requests: it closes the
      # listeners it inherited, starts the apps, runs their jobs, and on TERM stops them (a second TERM cuts the wait).
      class JobsProcess
        DEFAULT_SIGNALS = -> { ShutdownSignal.new(signals: ServiceLoop::WORKER_SIGNALS) }

        def initialize(server:, jobs:, apps:, shutdown_timeout:, out:, signals: DEFAULT_SIGNALS)
          @server = server
          @jobs = jobs
          @apps = apps
          @shutdown_timeout = shutdown_timeout
          @out = out
          @signals = signals
        end

        # Exit status of the process: always 0, the jobs it did not finish go back to the queue.
        def call
          trap("INT", "IGNORE")
          @server.close_inherited_listeners
          @apps.each(&:start)
          serve
          ServiceLoop::SUCCESS
        ensure
          @apps.each(&:stop)
        end

        private

        # The runners are built here, after the start: the database pool belongs to this process.
        def serve
          signals = @signals.call
          signals.install { Sync { |task| run_until_stopped(task.async { stop_on_signal(signals) }) } }
        end

        # The run ends as the stop begins, so the stop is waited for. When the jobs fail there is no signal to wait for:
        # the error goes up at once, and the pool replaces the process.
        def run_until_stopped(stopping)
          @jobs.run
          stopping.wait
        rescue StandardError
          stopping.stop
          raise
        end

        def stop_on_signal(signals)
          signals.wait
          @jobs.stop(timeout: @shutdown_timeout, interrupted: -> { signals.repeated? })
        end
      end
    end
  end
end
