# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # The lines a run prints when it is up: its state, the process count and the address of each served port.
      class RunBanner
        RUNNING_MESSAGE = "Boto running (Ctrl-C to stop)"
        RUNNING_RELOAD_MESSAGE = "Boto running (Ctrl-C to stop, reload on)"
        PROCESSES_MESSAGE = "%d processes"

        def initialize(out:)
          @out = out
        end

        def call(assignment, host:, reloading:, processes:, frontends:, companions:)
          @out.puts(reloading ? RUNNING_RELOAD_MESSAGE : RUNNING_MESSAGE)
          @out.puts format(PROCESSES_MESSAGE, processes) if processes > ProcessCount::SINGLE
          PortAnnouncement.new(assignment, host: host, frontends: frontends,
                                           companions: companions).lines.each do |line|
            @out.puts line
          end
        end
      end
    end
  end
end
