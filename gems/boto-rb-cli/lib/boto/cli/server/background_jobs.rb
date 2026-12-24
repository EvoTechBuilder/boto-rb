# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # The background jobs of a set of apps: one Runner per app that has a jobs plugin, each in a task of its own.
      # The runners are built by #run, so a process that forks or reloads gets its own; #prepare creates the tables.
      class BackgroundJobs
        attr_reader :apps

        # The jobs plugin of an app, found by duck typing: the CLI does not depend on the boto-rb-jobs gem.
        def self.plugin_of(app)
          return unless app.respond_to?(:plugins)

          app.plugins.find { |plugin| plugin.respond_to?(:runner) && plugin.respond_to?(:processes) }
        end

        def initialize(apps:, out:)
          @apps = apps
          @out = out
          @runners = []
        end

        # Processes of their own that the apps ask for: the largest of them, 0 when none asks.
        def processes = job_plugins.map(&:processes).max || 0

        def prepare
          job_plugins.each { |plugin| plugin.runner(output: @out).prepare }
        end

        # Runs until #stop. A runner that fails ends the others and raises here.
        def run
          @runners = job_plugins.map { |plugin| plugin.runner(output: @out) }
          Sync do
            barrier = Async::Barrier.new
            @runners.each { |runner| barrier.async { runner.run } }
            barrier.wait
          ensure
            barrier&.stop
          end
        end

        # Stops all the runners at once and waits up to `timeout` seconds. When `interrupted` turns true (a second
        # signal), the wait is shortened to none. Calling it again shortens the wait the same way.
        def stop(timeout:, interrupted: Server::NEVER)
          Async do |task|
            watcher = task.async { shorten_when(interrupted) }
            barrier = Async::Barrier.new
            @runners.each { |runner| barrier.async { runner.stop(timeout:) } }
            barrier.wait
          ensure
            watcher&.stop
          end.wait
        end

        private

        def job_plugins = @apps.filter_map { |app| self.class.plugin_of(app) }

        def shorten_when(interrupted)
          sleep Server::POLL_INTERVAL until interrupted.call
          @runners.each { |runner| runner.stop(timeout: 0) }
        end
      end
    end
  end
end
