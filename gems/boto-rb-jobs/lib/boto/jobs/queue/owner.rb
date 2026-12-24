# frozen_string_literal: true

require "securerandom"
require "socket"

module Boto
  module Jobs
    class Queue
      # The owner token of a claim: "host:pid:random". The panel shows the process from the first two parts, so the
      # token itself never leaves the process. The host is cut so the token fits the owner column (64 characters).
      module Owner
        HOST_LIMIT = 32
        RANDOM_BYTES = 8
        PROCESS = /\A([^:]+):(\d+):/

        module_function

        def token(host: Socket.gethostname, pid: Process.pid)
          "#{host[0, HOST_LIMIT]}:#{pid}:#{SecureRandom.hex(RANDOM_BYTES)}"
        end

        # "host:pid" of a token made by #token; nil for any other format.
        def process(owner)
          match = PROCESS.match(owner.to_s)
          match && "#{match[1]}:#{match[2]}"
        end
      end
    end
  end
end
