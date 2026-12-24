# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # What the companions of a development run read: their apps, and the configurations of the spas they show.
      # Their files load only with the whole solution in development and one process, so a broken one never stops a
      # production run.
      class CompanionSetup
        def initialize(env:, free_port:, run_plan:, frontend_setup:)
          @env = env
          @free_port = free_port
          @run_plan = run_plan
          @frontend_setup = frontend_setup
        end

        def apps(host:, enabled:)
          definitions = enabled ? Boto::CLI::Companion.all : []
          CompanionApps.new(definitions:, env: @env, free_port: @free_port, host:, enabled:)
        end

        # Read only when a companion runs: the spas' browser routes come from their config, not from a Boto::App.
        def frontends(plan, assignment, options, env_name, companions)
          return {} if companions.ports(assignment).empty?

          names = @run_plan.frontend_names(plan, assignment.ports)
          @frontend_setup.call(options).companion_configurations(plan, assignment, names:, env_name:)
        end
      end
    end
  end
end
