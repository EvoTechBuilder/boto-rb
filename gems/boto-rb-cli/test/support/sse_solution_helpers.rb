# frozen_string_literal: true

require "fileutils"
require "net/http"
require "rbconfig"
require "socket"
require "stringio"
require "tmpdir"

# Builds a solution with an SSE endpoint and runs it with `boto run`, as a real process.
module SseSolutionHelpers
  GEMS_ROOT = File.expand_path("../../..", __dir__)
  BOTO_LIB = File.join(GEMS_ROOT, "boto", "lib")
  BOTO_CLI_LIB = File.join(GEMS_ROOT, "boto-rb-cli", "lib")
  EXECUTABLE = File.join(GEMS_ROOT, "boto-rb-cli", "exe", "boto")
  SOLUTION = "shop"
  PROJECT = "store"
  GATEWAY = "edge"
  HEALTH_PATH = "/health/live"
  HOST = "127.0.0.1"
  DEV_TOKEN = "dev-token"
  AUTH_HEADER = { "authorization" => "Bearer #{DEV_TOKEN}" }.freeze
  STARTUP_TIMEOUT = 10
  STOP_TIMEOUT = 10
  PROBE_TIMEOUT = 1
  POLL_INTERVAL = 0.1

  # Health and pubsub only: the template's rate_limit would refuse the load scenario's 5 000 requests.
  PLUGINS = <<~RUBY
    # frozen_string_literal: true

    Boto::Plugin.configure do |plugin|
      plugin.use :health
      plugin.use :pubsub
    end
  RUBY

  # Replaces the template's development file, which merges an :auth without the strategy the base no longer has.
  DEVELOPMENT_PLUGINS = <<~RUBY
    # frozen_string_literal: true

    Boto::Plugin.configure do |plugin|
      plugin.use :auth, strategy: :bearer, tokens: %w[dev-token]
    end
  RUBY

  SCHEMA = <<~RUBY
    # frozen_string_literal: true

    class Store::OrderStatus < Boto::Schema
      field :status, String
    end
  RUBY

  EVENTS = <<~RUBY
    # frozen_string_literal: true

    class Store::Orders::Events < Boto::Endpoint
      get "/orders/:id/events"
      param :id, Integer
      events status: Store::OrderStatus

      def call(id:)
        subscription = subscribe("orders:\#{id}")
        stream(subscription) { |events| events.forward(subscription) }
      end
    end
  RUBY

  STATUS = <<~RUBY
    # frozen_string_literal: true

    class Store::Orders::Status < Boto::Endpoint
      post "/orders/:id/status"
      param :id, Integer
      body Store::OrderStatus

      def call(id:, body:)
        publish("orders:\#{id}", :status, { status: body.status })
        { published: true }
      end
    end
  RUBY

  # Writes the SSE endpoint into the webapi project; `streams` is the body of `app.streams` or nil.
  def create_sse_solution(root, streams: nil)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new([SOLUTION], cwd: root, **quiet).call
    dir = File.join(root, SOLUTION)
    Boto::CLI::Commands::Add.new(["webapi", PROJECT], cwd: dir, **quiet).call
    project_dir = File.join(dir, "apps", PROJECT)
    write_project_files(project_dir, streams)
    dir
  end

  def write_project_files(project_dir, streams)
    write(project_dir, "config/plugins.rb", PLUGINS)
    write(project_dir, "config/environments/development/plugins.rb", DEVELOPMENT_PLUGINS)
    write(project_dir, "config/app.rb", app_config(streams))
    write(project_dir, "src/schemas/order_status.rb", SCHEMA)
    write(project_dir, "src/endpoints/orders/events.rb", EVENTS)
    write(project_dir, "src/endpoints/orders/status.rb", STATUS)
  end

  def app_config(streams)
    body = streams ? "  app.streams #{streams}\n" : ""
    "# frozen_string_literal: true\n\nBoto.configure do |app|\n#{body}end\n"
  end

  def write(project_dir, relative_path, content)
    path = File.join(project_dir, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  # A gateway in front of the webapi, with its port fixed by its own .env (the gateway answers on its base port).
  def add_gateway(dir)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::Add.new(["gateway", GATEWAY, "--refs", PROJECT], cwd: dir, **quiet).call
    port = free_port
    write(File.join(dir, "apps", GATEWAY), ".env", "PORT=#{port}\n")
    port
  end

  def spawn_boto(dir, *arguments)
    Process.spawn(RbConfig.ruby, "-I", BOTO_LIB, "-I", BOTO_CLI_LIB, EXECUTABLE,
                  "run", *arguments, chdir: dir, out: File::NULL, err: File::NULL)
  end

  # The server accepts connections only after the boot, so the probe retries until the deadline.
  def wait_for_live(port, path = HEALTH_PATH)
    deadline = monotonic_now + STARTUP_TIMEOUT
    until live?(port, path)
      raise "server did not start within #{STARTUP_TIMEOUT}s" if monotonic_now > deadline

      sleep POLL_INTERVAL
    end
  end

  # A probe that gets no answer times out quickly, so a server stuck in its boot does not hang on the 60 s default.
  def live?(port, path)
    probe = Net::HTTP.new(HOST, port)
    probe.open_timeout = PROBE_TIMEOUT
    probe.read_timeout = PROBE_TIMEOUT
    probe.get(path)
    true
  rescue Errno::ECONNREFUSED, Errno::ECONNRESET, Net::OpenTimeout, Net::ReadTimeout
    false
  end

  # TERM starts the drain; the process must exit before STOP_TIMEOUT, or the test fails.
  def stop_and_wait(pid)
    Process.kill("TERM", pid)
    deadline = monotonic_now + STOP_TIMEOUT
    loop do
      reaped, status = Process.wait2(pid, Process::WNOHANG)
      return status if reaped
      raise "server did not exit within #{STOP_TIMEOUT}s" if monotonic_now > deadline

      sleep POLL_INTERVAL
    end
  end

  def free_port
    server = TCPServer.new(HOST, 0)
    server.addr[1]
  ensure
    server&.close
  end

  def monotonic_now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
