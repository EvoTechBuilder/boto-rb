# frozen_string_literal: true

# Real Boto::App instances for the panel tests: two services and a gateway that mounts them.
module PanelFakes
  STARTED_APPS = []

  # Stands in for the gateway's FrontendProxy: the gateway view shows a mount that answers frontend? as a spa.
  class Frontend
    def frontend? = true
  end

  # Stands in for Routing::Mounts of the gateway: the panel only reads [name, prefix, app] entries.
  Mounts = Data.define(:entries)

  module Gateway
  end

  # A project whose name the panel must not show in its top bar.
  module Borda
  end

  module Catalogo
    class ListProducts < Boto::Endpoint
      get "/products"
      def call = []
    end

    class CreateProduct < Boto::Endpoint
      post "/products"
      def call = {}
    end
  end

  # A page outside the namespace, as the web template's extension registers it.
  module Storefront
    class Index < Boto::Endpoint
      get "/page"
      def call = {}
    end
  end

  # What boto-rb-web's extension adds: a page, a raw route (an asset) and an action label.
  PAGE_EXTENSION = lambda do |builder|
    builder.endpoint(Storefront::Index)
    builder.raw("GET", "/raw", ->(_env) { [200, {}, []] })
    builder.label("POST", "/_boto/web/x#y", kind: :action)
  end

  module Pedidos
    class CreateOrder < Boto::Endpoint
      post "/orders"
      def call = {}
    end
  end

  # Stands in for the swagger plugin: its name makes the panel show a Swagger link.
  class SwaggerUi < Boto::Plugin
    scope :global

    def path = "/docs"
  end

  # Stands in for the Scalar plugin, in its own gem as well.
  class Scalar < Boto::Plugin
    scope :global

    def path = "/scalar"
  end

  # Same fields as Boto::CLI::Companion::Context: the panel reads these and nothing else.
  Context = Data.define(:solution, :apps, :frontends, :ports, :gateways, :env_name, :host)
  Solution = Data.define(:name)
  # What a spa served by Vite gives the companions: its Configuration, which only answers plugins.
  FrontendConfiguration = Data.define(:plugins, :env)

  # The plugins below are found by their class name (Telemetry -> :telemetry), as the panel finds the real ones.
  class Telemetry < Boto::Plugin
    scope :global

    def initialize(browser: false, **)
      super(**)
      @browser = browser
    end

    # Like the real plugin: a browser meta only when browser: is on.
    def browser_meta(base:) = @browser ? "{\"endpoint\":\"#{base}_boto/rum\"}" : nil
  end

  class Database < Boto::Plugin
    scope :global
  end

  # Stands in for the jobs plugin: the panel finds it by its name and reads no more than that.
  class Jobs < Boto::Plugin
    scope :global
  end

  # Stands in for the gateway plugin: the panel reads its mounts and nothing else.
  class GatewayPlugin < Boto::Plugin
    scope :global

    def self.plugin_name = :gateway

    attr_reader :mounts

    def initialize(mounts:, **)
      super(**)
      @mounts = mounts
    end
  end

  class TickSchema < Boto::Schema
    field :tick, Integer
  end

  # An endpoint that streams events, so the panel shows the Streams subtab for its app.
  module Streams
    class Ticks < Boto::Endpoint
      get "/ticks"
      events tick: TickSchema
      def call = nil
    end
  end

  class PingSchema < Boto::Schema
    field :text, String
  end

  # A WebSocket endpoint, which also reports to the stream observer: the panel shows the Streams subtab for it too.
  module Sockets
    class Chat < Boto::Endpoint
      get "/chat"
      socket receives: { ping: PingSchema }
      def call = connect { |_socket| nil }
    end
  end

  module_function

  def gateway_env
    Boto::Env.new({ "BOTO_ENV" => "development", "REDIS_URL" => "redis://localhost:6379/0",
                    "SENTRY_DSN" => "https://key@sentry.example/1" },
                  sources: { "BOTO_ENV" => "process", "REDIS_URL" => ".env", "SENTRY_DSN" => ".env.local" },
                  file_keys: %w[REDIS_URL SENTRY_DSN])
  end

  def catalogo_env
    Boto::Env.new({ "PORT" => "4101", "DATABASE_URL" => "postgres://catalogo:s3cret@localhost/catalogo_dev",
                    "NOTE" => "<script>alert(1)</script>" },
                  sources: { "PORT" => ".env", "DATABASE_URL" => "apps/catalogo/.env.development",
                             "NOTE" => "apps/catalogo/.env" },
                  file_keys: %w[PORT DATABASE_URL NOTE])
  end

  def pedidos_env
    Boto::Env.new({ "PORT" => "61042", "PAYMENT_API_KEY" => "k_live_123" },
                  sources: { "PORT" => "boto run", "PAYMENT_API_KEY" => ".env.local" },
                  file_keys: %w[PAYMENT_API_KEY])
  end

  def health(checks: {})
    Boto::Plugins::Health.new(env_name: "development", checks: checks)
  end

  def catalogo_app(checks: {}, port: 4101)
    started(Boto::App.new(namespace: Catalogo, plugins: [health(checks: checks)], env_name: "development",
                          port: port, env: catalogo_env))
  end

  def page_app
    started(Boto::App.new(namespace: Catalogo, env_name: "development", port: 4101, env: catalogo_env,
                          extensions: [PAGE_EXTENSION]))
  end

  def pedidos_app(port: nil, env: pedidos_env)
    started(Boto::App.new(namespace: Pedidos, env_name: "development", port: port, env: env))
  end

  # A started app may join the in-process monitor, so every app started here must be stopped by its test.
  def started(app)
    app.start
    STARTED_APPS << app
    app
  end

  def stop_started
    STARTED_APPS.reverse_each(&:stop)
    STARTED_APPS.clear
  end

  def default_services
    { "catalogo" => catalogo_app, "pedidos" => pedidos_app }
  end

  # A run's context: apps by name, ports by name, and gateways (name => refs) as the companion receives them.
  def context(apps:, frontends: {}, ports: {}, gateways: {}, host: "127.0.0.1")
    Context.new(solution: Solution.new(name: "loja"), apps: apps, frontends: frontends, ports: ports,
                gateways: gateways, env_name: "development", host: host)
  end

  # A run whose gateway (port 3000) mounts each service under /<name>, so the services' links go through it.
  def gateway_context(services:)
    mounts = services.map { |name, app| [name, "/#{name}", app] }
    gateway = run_app(Gateway, port: 3000, plugins: [gateway_plugin(mounts)], env: gateway_env)
    context(apps: { "gateway" => gateway, **services }, ports: { "gateway" => 3000 },
            gateways: { "gateway" => services.keys })
  end

  # The page of gateway_context. Its panel links stay under /_boto, as the page's paths did before.
  def page(services: default_services, base: "")
    Boto::ManagementUi::Panel::Page.for_context(context: gateway_context(services: services), env_name: "development",
                                                host: "localhost:3000", base: base,
                                                paths: Boto::ManagementUi::Panel::Paths.for("/_boto"))
  end

  # An app of the run with the given plugins; the namespace decides its endpoints.
  def run_app(namespace, port:, plugins: [], env: nil)
    started(Boto::App.new(namespace: namespace, plugins: plugins, env_name: "development", port: port, env: env))
  end

  def telemetry(browser: false) = Telemetry.new(env_name: "development", browser: browser)

  def frontend(browser: false, env: nil) = FrontendConfiguration.new(plugins: [telemetry(browser: browser)], env: env)

  def database = Database.new(env_name: "development")

  def jobs = Jobs.new(env_name: "development")

  # entries: [name, prefix, app] as the gateway plugin's mounts list them.
  def gateway_plugin(entries) = GatewayPlugin.new(mounts: Mounts.new(entries: entries), env_name: "development")
end
