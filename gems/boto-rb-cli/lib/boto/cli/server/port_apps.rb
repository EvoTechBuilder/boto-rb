# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # The Rack app of each project port of a run: with reload, a ReloadingApp that follows the Reloader's current app.
      module PortApps
        def self.build(runtime, ports, env_name:, reloading:)
          return ports.to_h { |_name, port| [port, runtime.app_for(port)] } if reloading

          ports.to_h { |name, port| [port, runtime.app(name, env_name: env_name)] }
        end
      end
    end
  end
end
