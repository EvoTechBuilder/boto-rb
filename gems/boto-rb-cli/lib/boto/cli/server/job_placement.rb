# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # Splits the jobs of a run's apps. Apps with processes: 0 run inside each serving process; apps with more run in
      # processes of their own. A single development process runs every job inside the server.
      class JobPlacement
        attr_reader :inline, :own

        # inline and own are nil when there are no jobs for them.
        def initialize(apps:, single_process:, out:)
          jobs = apps.filter_map { |app| (plugin = BackgroundJobs.plugin_of(app)) && [app, plugin] }
          own_jobs, inline_jobs = jobs.partition { |_app, plugin| !single_process && plugin.processes.positive? }
          @all = build(jobs, out)
          @own = build(own_jobs, out)
          @inline = build(inline_jobs, out)
        end

        def prepare = @all&.prepare

        def own_processes = own&.processes || 0

        # Several web processes, or a jobs process of its own even with a single one, need the supervisor.
        def workers?(web_processes) = web_processes > Server::ProcessCount::SINGLE || own_processes.positive?

        private

        def build(jobs, out)
          return if jobs.empty?

          BackgroundJobs.new(apps: jobs.map(&:first), out:)
        end
      end
    end
  end
end
