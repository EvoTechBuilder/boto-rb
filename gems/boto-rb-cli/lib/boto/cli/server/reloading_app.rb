# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # The Rack app the Server holds for one port: each request goes to the app the Reloader has at that moment.
      class ReloadingApp
        def initialize(reloader, port)
          @reloader = reloader
          @port = port
        end

        def call(env)
          current.call(env)
        end

        # The app of the boot the reloader has now for this port.
        def current = @reloader.current(@port)

        def drain!
          @reloader.drain!
        end

        # Companions read the app (plugins, endpoints, env): the reads go to the current boot, so a reload shows.
        def method_missing(name, ...)
          current.respond_to?(name) ? current.public_send(name, ...) : super
        end

        def respond_to_missing?(name, include_private = false) = current.respond_to?(name) || super
      end
    end
  end
end
