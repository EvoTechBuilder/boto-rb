# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # Chooses the projects a run serves and the port of each one. It works from the values the command passes in:
      # the solution root, the process env, the run's environment name and the free port picker.
      class RunPlan
        PORT_VARIABLE = "PORT"
        NO_API_MESSAGE = "%<name>s has no API to serve: add refs to it, or run `npm run dev` in %<path>s"

        # development: the run is in the development environment, where Vite serves a spa unless it has an app file.
        def initialize(cwd:, env:, env_name:, development:, free_port:, default_port:)
          @cwd = cwd
          @env = env
          @env_name = env_name
          @development = development
          @free_port = free_port
          @default_port = default_port
        end

        def select_projects(plan, options)
          return named_projects(plan, options[:project], explicit: options[:project_explicit]) if options[:project]

          servable = plan.topological_order.select { |project| servable?(project) }
          raise Error, "no servable projects (#{http_template_names.join(", ")})" if servable.none? { ruby_app?(_1) }

          servable
        end

        def assign_ports(projects, options)
          solo = options[:project] && projects.one?
          entries = projects.map { |project| port_entry(project, options, solo: solo) }
          base_port = options[:port] || @default_port
          PortPlan.new(entries: entries, base_port: base_port, host: options[:host], free_port: @free_port).call
        end

        def frontend_names(plan, ports)
          plan.projects.filter_map { |project| project.name if ports.key?(project.name) && frontend?(project) }
        end

        def ruby_ports(plan, ports)
          frontends = frontend_names(plan, ports)
          ports.reject { |name, _port| frontends.include?(name) }
        end

        private

        # A gateway runs with the refs it mounts, a frontend with the APIs it refs; any other project runs alone.
        def named_projects(plan, name, explicit:)
          project = named_project(plan, name, explicit: explicit)
          return [project] unless Boto::Templates.mounts_refs?(project.template) || frontend?(project)

          names = [project.name, *project.refs]
          selected = plan.topological_order.select { |candidate| names.include?(candidate.name) }
          return selected if selected.any? { ruby_app?(_1) }

          raise Error, format(NO_API_MESSAGE, name: project.name, path: project.path)
        end

        def named_project(plan, name, explicit:)
          project = plan.projects.find { |declared| declared.name == name }
          raise Error, Command.unknown_project_message(name, explicit: explicit) unless project
          raise Error, %(project "#{name}" (#{project.template}) cannot be served) unless servable?(project)

          project
        end

        def servable?(project)
          ruby_app?(project) || frontend?(project)
        end

        # Served by a Ruby process, one Boot app per port.
        def ruby_app?(project)
          Boto::Templates.http?(project.template) || site_app?(project)
        end

        def frontend?(project)
          Boto::Templates.frontend?(project.template) && !site_app?(project)
        end

        # A spa with config/plugins.rb is an app outside development; in development Vite serves it, as before.
        def site_app?(project)
          !@development && Frontend::AppFile.with_app?(project, root: @cwd)
        end

        def http_template_names = Boto::Templates.all.select(&:http).map(&:name)

        # Only the project's own .env files count, except for a lone named project (a service, or a gateway deployed
        # without its refs): a PORT from the process or the root .env would otherwise hit every project.
        def port_entry(project, options, solo:)
          gateway = Boto::Templates.mounts_refs?(project.template)
          declared = (solo && service_port(options)) || env_port(project)
          PortPlan::Entry.new(name: project.name, refs: project.refs, declared_port: declared, gateway: gateway)
        end

        # --port and the process PORT beat the service's own .env.
        def service_port(options)
          options[:port]&.to_s || @env[PORT_VARIABLE]
        end

        def env_port(project)
          Boto::Env::Files.read(File.join(@cwd, project.path), env_name: @env_name)[PORT_VARIABLE]
        end
      end
    end
  end
end
