# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # Builds the frontends' runner of a run (the spas Vite serves) and the configuration of the spas the companions
      # show. The clients come from the solution each time, so a reload regenerates them.
      class FrontendSetup
        def initialize(root:, host:, env:, path:, err:, client_sync_factory:, vite_factory:)
          @root = root
          @host = host
          @env = env
          @path = path
          @err = err
          @client_sync_factory = client_sync_factory
          @vite_factory = vite_factory
        end

        def runner(plan, runtime, assignment, names:, enabled:, companions: {})
          Frontend::Runner.new(
            plan: plan, names: names, ports: assignment.ports, gateways: assignment.gateways, root: @root,
            host: @host, path: @path, err: @err, enabled: enabled,
            client_sync: @client_sync_factory.call(root: @root, solution: plan, err: @err, apps: runtime),
            vite_factory: @vite_factory, companions: companions
          )
        end

        # A frontend whose API the reloaded Botofile removed has nothing to generate its client from: it is skipped.
        def regenerate(solution, runtime, assignment, names:, enabled:)
          declared = solution.projects.map(&:name)
          kept = names.select { |name| solution.project(name).refs.all? { declared.include?(_1) } }
          runner(solution, runtime, assignment, names: kept, enabled: enabled).prepare
        end

        def companion_configurations(plan, assignment, names:, env_name:)
          boot = Boto::Boot.new(plan, root: @root, env: @env, ports: assignment.ports, warn_output: @err)
          Companion::Frontends.configurations(plan, names, boot: boot, root: @root, env_name: env_name)
        end
      end
    end
  end
end
