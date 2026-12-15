# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Console < Command
        SUMMARY = "Open an IRB session with the solution's code loaded"
        USAGE = "Usage: boto console [project]"
        POSITION = 15
        LOADED_MESSAGE = "Boto console (%<env>s): %<names>s"
        DEFAULT_REPL = lambda {
          require "irb"
          TOPLEVEL_BINDING.irb
        }

        def initialize(argv, out:, err:, cwd:, env: ENV, invoked_from: nil, repl: DEFAULT_REPL)
          super(argv, out: out, err: err, cwd: cwd, env: env, invoked_from: invoked_from)
          @repl = repl
        end

        def call
          plan = solution
          env_name = env.fetch(Run::ENV_VARIABLE, Run::DEFAULT_ENV)
          boot = Boto::Boot.new(plan, root: cwd, env: env)
          names = names_to_load(plan)
          load_projects(boot, plan, names, env_name)
          out.puts format(LOADED_MESSAGE, env: env_name, names: names.join(", "))
          repl.call
          SUCCESS
        ensure
          boot&.shutdown
        end

        private

        attr_reader :repl

        # Without a project the whole solution loads; with one, only it and the projects it references.
        def names_to_load(plan)
          name = requested_name(plan)
          return plan.topological_order.map(&:name) unless name

          plan.dependencies_of(name) + [name]
        end

        def requested_name(plan)
          raise Error, USAGE if argv.size > 1

          explicit = argv.first
          name = explicit || default_project
          return unless name

          verify_project(plan, name, explicit: explicit)
          name
        end

        def verify_project(plan, name, explicit:)
          plan.project(name)
        rescue KeyError
          raise Error, self.class.unknown_project_message(name, explicit: explicit)
        end

        # HTTP projects start their plugins through the app; the others only load their code.
        def load_projects(boot, plan, names, env_name)
          names.each do |name|
            if Boto::Templates.http?(plan.project(name).template)
              boot.app(name, env_name: env_name)
            else
              boot.load(name)
            end
          end
        end
      end
    end
  end
end
