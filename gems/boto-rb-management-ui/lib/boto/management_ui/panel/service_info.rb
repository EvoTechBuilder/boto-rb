# frozen_string_literal: true

module Boto
  module ManagementUi
    class Panel
      # What the panel shows of one service. Route paths have no prefix; the prefix is added to the links.
      # type: gateway, spa or service (context only); via: the address behind a gateway; tabs: the subtabs
      # (context only).
      ServiceInfo = Data.define(:name, :prefix, :kind, :port, :random_port, :health, :routes, :openapi, :swagger,
                                :scalar, :env, :type, :via, :tabs)

      class ServiceInfo
        Route = Data.define(:verb, :path, :endpoint)

        OPENAPI_PATH = Boto::App::OPENAPI_PATH
        OPENAPI_PLUGIN = :openapi
        SWAGGER_PLUGIN = :swagger_ui
        SCALAR_PLUGIN = :scalar
        SERVICE = :service
        FRONTEND = :frontend

        # A frontend has no app of its own in the gateway: its mount answers frontend? (the gateway's FrontendProxy),
        # and it is shown as "vite" with no routes. Duck typing: this gem does not depend on the gateway.
        def self.for_entry(name, prefix, mounted, solution_keys, host: nil)
          return frontend(name, prefix) if mounted.respond_to?(:frontend?)

          build(name, prefix, mounted, solution_keys, host: host)
        end

        def self.frontend(name, prefix)
          no_check = HealthProbe::Result.new(status: HealthProbe::NONE, detail: nil)
          new(name: name, prefix: prefix, kind: FRONTEND, port: nil, random_port: false,
              health: no_check, routes: [], openapi: nil, swagger: nil, scalar: nil, env: [],
              type: nil, via: nil, tabs: nil)
        end

        # host: the panel request's host, so a service with :hosts accepts the probe as it accepts the panel.
        # origin: where the doc links point (the panel's own mount by default, a gateway or the service's port otherwise).
        def self.build(name, prefix, app, solution_keys, host: nil, origin: prefix)
          new(name: name, prefix: prefix, kind: SERVICE, port: app.port, random_port: random_port?(app),
              health: HealthProbe.check(app, host: host), routes: routes_of(app),
              openapi: "#{origin}#{openapi_path(app)}", swagger: doc_link(app, origin, SWAGGER_PLUGIN),
              scalar: doc_link(app, origin, SCALAR_PLUGIN),
              env: EnvRows.project(app.env, solution_keys), type: nil, via: nil, tabs: nil)
        end

        def self.random_port?(app)
          app.env&.source(EnvRows::PORT) == EnvRows::BOTO_RUN_SOURCE
        end

        def self.routes_of(app)
          app.endpoints.map do |endpoint|
            verb, path = app.route_for(endpoint)
            Route.new(verb: verb, path: path, endpoint: endpoint.name)
          end
        end

        # The OpenAPI plugin keeps its own path; without it the core serves the default in development.
        def self.openapi_path(app)
          plugin = plugin_named(app, OPENAPI_PLUGIN)
          plugin ? plugin.path : OPENAPI_PATH
        end

        def self.doc_link(app, prefix, name)
          plugin = plugin_named(app, name)
          "#{prefix}#{plugin.path}" if plugin
        end

        def self.plugin_named(app, name)
          app.plugins.find { |plugin| plugin.class.plugin_name == name }
        end

        def frontend? = kind == FRONTEND

        def ready? = health.status == HealthProbe::READY

        def failing? = health.status == HealthProbe::FAILING
      end
    end
  end
end
