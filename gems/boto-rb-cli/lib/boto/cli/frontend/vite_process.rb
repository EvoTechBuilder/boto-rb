# frozen_string_literal: true

module Boto
  module CLI
    module Frontend
      # Runs the Vite dev server of a spa project in its own process group, so stop reaches Node and what it starts.
      # TERM goes first; KILL only when the group is still running after the timeout.
      class ViteProcess
        NPM = "npm"
        NODE_MODULES = "node_modules"
        TERM = "TERM"
        KILL = "KILL"
        STOP_TIMEOUT = 5
        POLL_INTERVAL = 0.05
        MONOTONIC_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
        DEFAULT_SPAWNER = ->(env, *argv, **options) { Process.spawn(env, *argv, **options) }
        DEFAULT_PAUSE = ->(seconds) { sleep(seconds) }
        MISSING_MODULES_MESSAGE = "%<dir>s has no node_modules: run `npm install` in that folder first"
        MISSING_NPM_MESSAGE = "npm was not found in PATH: install Node.js to run the Vite dev server of the spa"

        def initialize(dir:, port:, host:, env: {}, spawner: DEFAULT_SPAWNER,
                       path: ENV.fetch("PATH", ""), process: Process, clock: MONOTONIC_CLOCK,
                       pause: DEFAULT_PAUSE, stop_timeout: STOP_TIMEOUT)
          @dir = dir
          @port = port
          @host = host
          @env = env
          @spawner = spawner
          @path = path
          @process = process
          @clock = clock
          @pause = pause
          @stop_timeout = stop_timeout
          @pid = nil
        end

        def start
          check_node_modules
          check_npm
          @pid = @spawner.call(@env, *command, pgroup: true, chdir: @dir)
        end

        def stop
          return if @pid.nil?

          signal(TERM)
          escalate unless wait_for_exit
          @pid = nil
        end

        private

        def command
          [NPM, "run", "dev", "--", "--port", @port.to_s, "--strictPort", "--host", @host.to_s]
        end

        def check_node_modules
          return if File.directory?(File.join(@dir, NODE_MODULES))

          raise Error, format(MISSING_MODULES_MESSAGE, dir: @dir)
        end

        def check_npm
          return if @path.split(File::PATH_SEPARATOR).any? { |bin| File.executable?(File.join(bin, NPM)) }

          raise Error, MISSING_NPM_MESSAGE
        end

        def wait_for_exit
          deadline = now + @stop_timeout
          until exited?
            return false if now >= deadline

            @pause.call(POLL_INTERVAL)
          end
          true
        end

        def escalate
          signal(KILL)
          @process.wait2(@pid)
        rescue Errno::ECHILD
          nil # already reaped
        end

        def exited?
          !@process.wait2(@pid, Process::WNOHANG).nil?
        rescue Errno::ECHILD
          true
        end

        def signal(name)
          @process.kill(name, -@pid)
        rescue Errno::ESRCH
          nil # the group is already gone
        end

        def now = @clock.call
      end
    end
  end
end
