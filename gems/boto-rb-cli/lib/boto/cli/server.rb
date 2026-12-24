# frozen_string_literal: true

require "async"
require "async/http/endpoint"
require "falcon/server"

module Boto
  module CLI
    # Serves one Rack app per port, all of them inside a single Async reactor.
    class Server
      DEFAULT_HOST = "127.0.0.1"
      MONOTONIC_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      NEVER = -> { false }
      POLL_INTERVAL = 0.02
      CUT_MESSAGE = "Cut by shutdown"
      DEFAULT_IO_TIMEOUT = 30
      IO_TIMEOUT_VARIABLE = "BOTO_IO_TIMEOUT"
      HEARTBEAT_MESSAGE = "streams heartbeat (%<heartbeat>s s) must be shorter than the IO timeout " \
                          "(%<io_timeout>s s): set app.streams heartbeat: or --io-timeout"

      attr_reader :apps_by_port, :host, :io_timeout

      # Resolves --io-timeout, then BOTO_IO_TIMEOUT, then the default: seconds, a positive number.
      def self.resolve_io_timeout(option:, env:)
        return parse_io_timeout(option) if option

        text = env[IO_TIMEOUT_VARIABLE]
        text.nil? || text.empty? ? DEFAULT_IO_TIMEOUT : parse_io_timeout(text)
      end

      def self.parse_io_timeout(value)
        seconds = Float(value, exception: false)
        raise Error, %(invalid io timeout "#{value}" (a positive number of seconds)) unless seconds&.positive?

        seconds
      end
      private_class_method :parse_io_timeout

      # io_timeout: seconds a client may stay silent on a connection (headers, body, keep-alive) before it is cut.
      # background: the BackgroundJobs of this process, run inside the reactor and stopped with the drain.
      def initialize(apps_by_port, host: DEFAULT_HOST, clock: MONOTONIC_CLOCK, monitor: nil,
                     io_timeout: DEFAULT_IO_TIMEOUT, background: nil)
        @apps_by_port = apps_by_port
        @host = host
        @io_timeout = io_timeout
        check_heartbeats!
        @clock = clock
        @monitor = monitor
        @background = background
        @tracker = RequestTracker.new
        @listeners = []
        @bound = {}
        @server_tasks = []
        @closing = false
      end

      # Opens the listeners before #run, so forked workers can inherit the same sockets. Call it at most once.
      def bind
        apps_by_port.each_key { |port| @bound[port] = open_listener(port) }
        self
      end

      # Blocks until the server stops. The block runs as a task inside the reactor, so it can call #drain.
      def run(&)
        Async do |task|
          apps_by_port.each { |port, app| task.async { listen(app, port) } }
          task.async { @background.run } if @background
          task.async(&) if block_given?
          task.async { @monitor.run } if @monitor
        end
      end

      # Stops accepting connections, then waits up to `timeout` for the requests and the SSE streams in flight.
      # The background jobs stop at the same time, with the same timeout, and the drain waits for them too.
      # Returns true when they all finished in time; otherwise cuts the ones still running. Call it inside the reactor.
      def drain(delay:, timeout:, interrupted: NEVER)
        apps_by_port.each_value { |app| app.drain! if app.respond_to?(:drain!) }
        stopping = stop_background(timeout:, interrupted:)
        pause(delay, interrupted)
        close_listeners
        drained = wait_for_work(timeout, interrupted)
        cut_all unless drained
        stop_servers
        # The monitor's run is a reactor task, so the reactor only ends once it stops.
        @monitor&.stop
        stopping&.wait
        drained
      end

      # For a forked process that serves nothing (a jobs process): closes the listeners it inherited, so the port
      # closes with the parent's. Unlike #drain, this server stays open in the parent.
      def close_inherited_listeners = @listeners.each(&:close)

      private

      def stop_background(timeout:, interrupted:)
        return unless @background

        Async { @background.stop(timeout:, interrupted:) }
      end

      # An SSE stream writes only its heartbeat while idle, so a heartbeat as long as the IO timeout would cut it.
      def check_heartbeats!
        apps_by_port.each_value do |app|
          heartbeat = app.respond_to?(:stream_heartbeat) && app.stream_heartbeat
          next unless heartbeat && heartbeat >= io_timeout

          raise Error, format(HEARTBEAT_MESSAGE, heartbeat:, io_timeout:)
        end
      end

      # Binding yields to the reactor (address resolution on Ruby 3.4), so a drain can run before the listener
      # or the server task is registered; each is closed here when that happened.
      def listen(app, port)
        endpoint, listener = @bound.fetch(port) { open_listener(port) }
        return listener.close if @closing

        server_task = falcon_server(app, endpoint, listener).run
        @server_tasks << server_task
        server_task.stop if @closing
        server_task.wait
      rescue IOError
        # Closing the listener is how drain ends the accept loop; any other IOError is a real failure.
        raise unless @closing
      end

      # Binding may yield to the reactor, so it runs inside Sync: it works with or without a running reactor.
      def open_listener(port)
        endpoint = Async::HTTP::Endpoint.parse("http://#{host}:#{port}", timeout: io_timeout)
        listener = Sync { endpoint.bound }
        @listeners << listener
        [endpoint, listener]
      end

      # Falcon's HTTP cache is on by default and would replay GET responses without reaching the app,
      # skipping auth, rate limits and per-user data; an API server must not cache, so it is disabled.
      def falcon_server(app, endpoint, listener)
        middleware = Falcon::Server.rack_middleware(@tracker.wrap(app), cache: false)
        Falcon::Server.new(middleware, listener, protocol: endpoint.protocol, scheme: endpoint.scheme)
      end

      def close_listeners
        @closing = true
        @listeners.each(&:close)
      end

      # Once the requests are done, the server tasks are stopped explicitly: on Ruby 3.4 the accept loop does
      # not end when its listener closes, and keep-alive connections would hold them open on any version.
      def stop_servers
        @server_tasks.each(&:stop)
      end

      def pause(seconds, interrupted)
        deadline = now + seconds
        sleep POLL_INTERVAL until interrupted.call || now >= deadline
      end

      def wait_for_work(timeout, interrupted)
        deadline = now + timeout
        sleep POLL_INTERVAL until idle? || interrupted.call || now >= deadline
        idle?
      end

      def idle? = @tracker.count.zero? && stream_registries.sum(&:count).zero?

      # The closers of the streams already ran at drain (they close the io), so cutting only has to end the fibers
      # that are still inside the block; a stream that is not in the registry has no fiber to cut.
      def cut_all
        @tracker.cut_all
        stream_registries.each { |registry| registry.fibers.each { |fiber| cut_stream(fiber) } }
      end

      def cut_stream(fiber)
        Fiber.scheduler.raise(fiber, Async::Cancel, CUT_MESSAGE) if fiber.alive?
      end

      def stream_registries = apps_by_port.each_value.filter_map { |app| app.streams if app.respond_to?(:streams) }

      def now = @clock.call
    end
  end
end
