# frozen_string_literal: true

require "socket"

module Boto
  module CLI
    class Server
      # The collaborators a run builds when its caller passes none: the production ones, used by `boto run` and `boto deploy`.
      module Defaults
        SERVER = lambda do |apps_by_port, host:, monitor: nil, io_timeout: Boto::CLI::Server::DEFAULT_IO_TIMEOUT,
                            background: nil|
          Boto::CLI::Server.new(apps_by_port, host:, monitor:, io_timeout:, background:)
        end
        WORKER_POOL = lambda do |count:, timeout:, err:|
          Boto::CLI::Server::WorkerPool.new(count:, timeout:, err:)
        end
        CLIENT_SYNC = lambda do |root:, solution:, err:, apps:|
          Frontend::ClientSync.new(root:, solution:, err:, apps:)
        end
        VITE = ->(**options) { Frontend::ViteProcess.new(**options) }
        MONITOR_TOKEN = Boto::CLI::Server::MonitorToken.new
        # shortcut: the port is free when picked, not when bound; another process could take it in between (rare in dev, the boot then fails).
        FREE_PORT = ->(host) { TCPServer.open(host, 0) { |server| server.addr[1] } }
      end
    end
  end
end
