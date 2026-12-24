# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # Runs a started server until a shutdown signal, then drains it: in this process or in forked workers that
      # share the listeners. `boto run` and `boto deploy` (APIs and the static site of a spa) both serve through it.
      class ServiceLoop
        DRAIN_MESSAGE = "Stopping (draining up to %g s)"
        # Time the supervisor allows the workers beyond their drain, before it kills them.
        EXIT_MARGIN = 5
        WORKER_SIGNALS = %w[TERM].freeze
        SUCCESS = 0
        FAILURE = 1

        def self.check_shutdown!(shutdown_timeout:, drain_delay:)
          raise Error, %(invalid shutdown timeout "#{shutdown_timeout}") unless shutdown_timeout.positive?
          raise Error, %(invalid drain delay "#{drain_delay}") if drain_delay.negative?
        end

        def initialize(server:, shutdown_timeout:, drain_delay:, out:, err:, worker_pool_factory:)
          @server = server
          @shutdown_timeout = shutdown_timeout
          @drain_delay = drain_delay
          @out = out
          @err = err
          @worker_pool_factory = worker_pool_factory
        end

        # Exit status 1 when a second signal cut the drain short, 0 otherwise.
        def run(signals = ShutdownSignal.new)
          signals.install { @server.run { drain_on_signal(signals) } }
          signals.repeated? ? FAILURE : SUCCESS
        end

        # The listeners are bound before the fork, so every worker inherits them. Connections never cross the fork:
        # the parent stops the apps (and runs the block) before forking, and each worker starts its own.
        # jobs: the BackgroundJobs that get processes of their own (nil for none); the pool runs each as a jobs process.
        def run_workers(count:, apps: [], jobs: nil)
          @server.bind
          apps.each(&:stop)
          yield if block_given?
          pool = @worker_pool_factory.call(count: count, timeout: worker_timeout, err: @err)
          pool.run(**jobs_processes(apps, jobs)) { serve_worker(apps) }
        end

        private

        def jobs_processes(apps, jobs)
          return {} unless jobs

          { background: JobsProcess.new(server: @server, jobs:, apps:, shutdown_timeout: @shutdown_timeout, out: @out),
            background_count: jobs.processes }
        end

        # The worker takes only TERM: a terminal Ctrl-C reaches the whole group, and the supervisor passes TERM on.
        # Handling INT too would count one stop as two and cut the drain short.
        def serve_worker(apps)
          trap("INT", "IGNORE")
          apps.each(&:start)
          run(ShutdownSignal.new(signals: WORKER_SIGNALS))
        ensure
          apps.each(&:stop)
        end

        def worker_timeout = @shutdown_timeout + @drain_delay + EXIT_MARGIN

        def drain_on_signal(signals)
          signals.wait
          @out.puts format(DRAIN_MESSAGE, @shutdown_timeout)
          @server.drain(delay: @drain_delay, timeout: @shutdown_timeout, interrupted: -> { signals.repeated? })
        end
      end
    end
  end
end
