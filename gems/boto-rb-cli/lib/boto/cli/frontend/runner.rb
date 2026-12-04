# frozen_string_literal: true

require "json"

module Boto
  module CLI
    module Frontend
      # Starts the Vite dev server of each frontend that `boto run` serves (proposta 0040). The Ruby servers stay
      # in the process; a frontend is only a child process with the env its vite.config.ts reads.
      class Runner
        FRONTEND_HOST = "127.0.0.1"
        ROOT_PATH = "/"
        BASE_PATH_VARIABLE = "BOTO_BASE_PATH"
        HMR_PORT_VARIABLE = "BOTO_HMR_PORT"
        PROXY_VARIABLE = "BOTO_PROXY"
        CLIENT_FAILED_MESSAGE = "boto run: client of %<name>s was not generated (%<error>s); Vite starts anyway"
        START_FAILED_MESSAGE = "boto run: %<name>s did not start (%<error>s); the APIs keep running"
        DISABLED_MESSAGE = "boto run: %<names>s not started: frontends need development and a single process"
        MANAGEMENT_UI = :management_ui
        # The spa's telemetry: the dev server forwards <base>_boto/ to the spa's path in the management UI.
        MANAGEMENT_MOUNT = "_boto"
        MANAGEMENT_SPA_PATH = "/spas/%<name>s"

        # names: the frontends to run. ports: name => port of every served project. gateways: name => its refs.
        # companions: name => port of the companions served (the management UI proxies the spas' telemetry).
        # enabled: false only warns, so the caller can ask for every frontend without checking the mode itself.
        def initialize(plan:, names:, ports:, gateways:, root:, host:, path:, err:, enabled:,
                       client_sync:, vite_factory:, companions: {})
          @plan = plan
          @names = names
          @ports = ports
          @gateways = gateways
          @companions = companions
          @root = root
          @host = host
          @path = path
          @err = err
          @enabled = enabled
          @client_sync = client_sync
          @vite_factory = vite_factory
          @running = []
        end

        # The clients are written before the servers start, because generating one boots the solution.
        def prepare
          return unless @enabled

          @names.each { |name| write_client(name) }
        end

        def start
          return if @names.empty?
          return @err.puts(format(DISABLED_MESSAGE, names: @names.join(", "))) unless @enabled

          @names.each { |name| spawn(name) }
        end

        def stop
          @running.each(&:stop)
          @running.clear
        end

        private

        def write_client(name)
          @client_sync.write(name)
        rescue StandardError => error
          @err.puts format(CLIENT_FAILED_MESSAGE, name: name, error: error.message)
        end

        def spawn(name)
          vite = @vite_factory.call(dir: dir_of(name), port: @ports.fetch(name), host: @host,
                                    env: vite_env(name), path: @path)
          vite.start
          @running << vite
        rescue Boto::CLI::Error => error
          @err.puts format(START_FAILED_MESSAGE, name: name, error: error.message)
        end

        def dir_of(name) = File.join(@root, @plan.project(name).path)

        # Behind a gateway the HMR socket goes straight to the Vite port.
        def vite_env(name)
          env = { PROXY_VARIABLE => proxy_json(name), BASE_PATH_VARIABLE => base_path(name) }
          return env unless gateway?(name)

          env.merge(HMR_PORT_VARIABLE => @ports.fetch(name).to_s)
        end

        # Behind a gateway the page lives under /<name>/.
        def base_path(name) = gateway?(name) ? "/#{name}/" : ROOT_PATH

        def gateway?(name) = @gateways.any? { |_gateway, refs| refs.include?(name) }

        def proxy_json(name)
          routes = @plan.project(name).refs.to_h { |ref| ["/#{ref}", "http://#{FRONTEND_HOST}:#{@ports.fetch(ref)}"] }
          JSON.generate(routes.merge(management_route(name)))
        end

        def management_route(name)
          port = @companions[MANAGEMENT_UI]
          return {} unless port

          mount = "#{base_path(name)}#{MANAGEMENT_MOUNT}"
          target = "http://#{FRONTEND_HOST}:#{port}#{format(MANAGEMENT_SPA_PATH, name: name)}"
          { mount => target }
        end
      end
    end
  end
end
