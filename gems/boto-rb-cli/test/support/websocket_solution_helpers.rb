# frozen_string_literal: true

require "fileutils"
require "json"
require "openssl"
require "stringio"
require "support/sse_solution_helpers"

# Builds a solution with WebSocket endpoints and runs it with `boto run`, as a real process. The process helpers
# (spawn, probe, stop) come from SseSolutionHelpers; this module adds the socket project and the token encodings.
module WebsocketSolutionHelpers
  include SseSolutionHelpers

  ROOM_PATH = "/room"
  ANNOUNCE_PATH = "/announce"
  BOTO_PROTOCOL = "boto.v1"
  BEARER_PREFIX = "boto.bearer."
  JWT_SECRET = "integration-secret-with-more-than-32-bytes"
  JWT_ALGORITHM = "HS256"
  JWT_LIFETIME_SECONDS = 3600
  TELEMETRY_LOG = "boto.log"

  BEARER_PLUGINS = <<~RUBY
    # frozen_string_literal: true

    Boto::Plugin.configure do |plugin|
      plugin.use :health
      plugin.use :pubsub
      plugin.use :auth, strategy: :bearer, tokens: %w[dev-token]
    end
  RUBY

  BEARER_TELEMETRY_PLUGINS = <<~RUBY
    # frozen_string_literal: true

    Boto::Plugin.configure do |plugin|
      plugin.use :health
      plugin.use :pubsub
      plugin.use :telemetry
      plugin.use :auth, strategy: :bearer, tokens: %w[dev-token]
    end
  RUBY

  JWT_PLUGINS = <<~RUBY.freeze
    # frozen_string_literal: true

    Boto::Plugin.configure do |plugin|
      plugin.use :health
      plugin.use :pubsub
      plugin.use :auth, strategy: :jwt, algorithms: [#{JWT_ALGORITHM.inspect}], secret: #{JWT_SECRET.inspect}
    end
  RUBY

  # The development file of the template merges an :auth of its own, so it is replaced by an empty one.
  EMPTY_DEVELOPMENT_PLUGINS = <<~RUBY
    # frozen_string_literal: true

    Boto::Plugin.configure do |plugin|
    end
  RUBY

  SAY = <<~RUBY
    # frozen_string_literal: true

    class Store::Say < Boto::Schema
      field :text, String
    end
  RUBY

  ROOM = <<~RUBY
    # frozen_string_literal: true

    class Store::Room < Boto::Endpoint
      get "/room"
      socket receives: { say: Store::Say }, sends: { say: Store::Say }

      def call
        updates = subscribe("room")
        connect(updates) do |socket|
          socket.relay(updates)
          socket.each { |message| publish("room", :say, { text: message.data.text }) }
        end
      end
    end
  RUBY

  ANNOUNCE = <<~RUBY
    # frozen_string_literal: true

    class Store::Announce < Boto::Endpoint
      post "/announce"
      body Store::Say

      def call(body:)
        publish("room", :say, { text: body.text })
        { published: true }
      end
    end
  RUBY

  # Writes the socket project; `plugins` is the config/plugins.rb of the store project.
  def create_websocket_solution(root, plugins: BEARER_PLUGINS)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new([SOLUTION], cwd: root, **quiet).call
    dir = File.join(root, SOLUTION)
    Boto::CLI::Commands::Add.new(["webapi", PROJECT], cwd: dir, **quiet).call
    project_dir = File.join(dir, "apps", PROJECT)
    write(project_dir, "config/plugins.rb", plugins)
    write(project_dir, "config/environments/development/plugins.rb", EMPTY_DEVELOPMENT_PLUGINS)
    write(project_dir, "config/app.rb", "# frozen_string_literal: true\n\nBoto.configure do |app|\nend\n")
    write(project_dir, "src/schemas/say.rb", SAY)
    write(project_dir, "src/endpoints/room.rb", ROOM)
    write(project_dir, "src/endpoints/announce.rb", ANNOUNCE)
    dir
  end

  # The subprotocol that carries a token: base64url without padding, as a browser can send it.
  def bearer_protocol(token) = "#{BEARER_PREFIX}#{base64url(token)}"

  def base64url(bytes) = [bytes].pack("m0").tr("+/", "-_").delete("=")

  # An HS256 token signed with the project's secret, so the test needs no jwt gem.
  def jwt_token(claims, secret: JWT_SECRET)
    header = base64url(JSON.generate({ alg: JWT_ALGORITHM, typ: "JWT" }))
    payload = base64url(JSON.generate(claims.merge("exp" => Time.now.to_i + JWT_LIFETIME_SECONDS)))
    signature = OpenSSL::HMAC.digest("SHA256", secret, "#{header}.#{payload}")
    "#{header}.#{payload}.#{base64url(signature)}"
  end

  # Starts `boto run` with its output in `log`, so a test can read what the process printed.
  def spawn_boto_logged(dir, log, *)
    Process.spawn(RbConfig.ruby, "-I", BOTO_LIB, "-I", BOTO_CLI_LIB, EXECUTABLE,
                  "run", *, chdir: dir, out: log, err: %i[child out])
  end

  # Runs the solution (the store on its own port, or behind the gateway) and stops it in ensure.
  def with_websocket_server(plugins: BEARER_PLUGINS, gateway: false, log: nil)
    Dir.mktmpdir do |root|
      dir = create_websocket_solution(root, plugins:)
      port = gateway ? add_gateway(dir) : free_port
      pid = start_process(dir, port, gateway:, log:)
      begin
        wait_for_live(port, gateway ? "/" : HEALTH_PATH)
        yield port, gateway ? "/#{PROJECT}" : ""
      ensure
        terminate_process(pid)
      end
    end
  end

  def start_process(dir, port, gateway:, log:)
    args = gateway ? [] : ["--port", port.to_s]
    return spawn_boto(dir, *args) unless log

    spawn_boto_logged(dir, log, *args)
  end

  # A server the test already stopped is gone (ESRCH or ECHILD); the others get the same bounded wait.
  def terminate_process(pid)
    Process.kill("TERM", pid)
    stop_and_wait(pid)
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  end
end
