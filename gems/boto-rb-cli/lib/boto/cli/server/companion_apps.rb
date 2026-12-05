# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # Ports and Rack apps of the companions a run serves beside its solution. free_port is called with the host and
      # returns a port the OS found free; the caller decides when companions run at all.
      class CompanionApps
        # ports: name => Integer, for the announcement. apps_by_port: port => app, merged into the server's apps.
        Served = Data.define(:ports, :apps_by_port)
        NONE = Served.new(ports: {}.freeze, apps_by_port: {}.freeze).freeze
        FREE_PORT = 0
        INVALID_MESSAGE = %(companion :%<name>s: invalid %<variable>s "%<value>s")
        CONFLICT_MESSAGE = "companion :%<name>s uses port %<port>d, already taken"

        # enabled: false when the run serves only some projects, several processes, or outside development.
        def initialize(definitions:, env:, free_port:, host:, enabled:)
          @definitions = definitions
          @env = env
          @free_port = free_port
          @host = host
          @enabled = enabled
        end

        # name => port of each companion. Taken once per run: the run needs them before boot (the projects' env reads
        # the management ui's URL from them), and the apps are built only after that.
        def ports(assignment)
          @ports ||= active? ? assign_ports(assignment.ports.values) : {}.freeze
        end

        # assignment: the PortPlan::Result of the projects. apps_by_port: port => app, as the projects are served.
        # frontends: name => Configuration of the spas served by Vite (see Companion::Frontends).
        def call(solution:, assignment:, ruby_ports:, apps_by_port:, env_name:, frontends: {})
          return NONE unless active?

          companion_ports = ports(assignment)
          context = Companion::Context.new(solution: solution, apps: apps_by_name(ruby_ports, apps_by_port),
                                           frontends: frontends, ports: assignment.ports, gateways: assignment.gateways,
                                           env_name: env_name, host: host)
          apps = definitions.to_h do |definition|
            [companion_ports.fetch(definition.name), definition.app_block.call(context)]
          end
          Served.new(ports: companion_ports, apps_by_port: apps)
        end

        # A companion's app starts with the run and stops with it, as the projects' apps do at boot and shutdown.
        def start(served)
          served.apps_by_port.each_value { |app| app.start if app.respond_to?(:start) }
        end

        def stop(served)
          served&.apps_by_port&.each_value { |app| app.stop if app.respond_to?(:stop) }
        end

        private

        attr_reader :definitions, :env, :free_port, :host, :enabled

        def active? = enabled && definitions.any?

        # Each companion takes its port after the projects and the companions before it, so no two share one.
        def assign_ports(taken)
          definitions.each_with_object({}) do |definition, ports|
            ports[definition.name] = port_for(definition, taken + ports.values)
          end
        end

        def port_for(definition, taken)
          port = requested_port(definition)
          return free_unused_port(taken) if port == FREE_PORT
          raise Error, format(CONFLICT_MESSAGE, name: definition.name, port: port) if taken.include?(port)

          port
        end

        def requested_port(definition)
          value = env[definition.env]
          return definition.default if value.nil? || value.empty?
          return value.to_i if PortPlan::PORT_PATTERN.match?(value) && PortPlan::PORT_RANGE.cover?(value.to_i)

          raise Error, format(INVALID_MESSAGE, name: definition.name, variable: definition.env, value: value)
        end

        def free_unused_port(taken)
          port = free_port.call(host)
          port = free_port.call(host) while taken.include?(port)
          port
        end

        def apps_by_name(ruby_ports, apps_by_port)
          ruby_ports.to_h { |name, port| [name, apps_by_port.fetch(port)] }
        end
      end
    end
  end
end
