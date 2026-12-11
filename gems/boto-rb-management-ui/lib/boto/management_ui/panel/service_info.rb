# frozen_string_literal: true

module Boto
  module ManagementUi
    class Panel
      # What the panel shows of one service. Route paths have no prefix; the prefix is added to the links.
      # type: gateway, spa or service; via: the address behind a gateway; tabs: the subtabs.
      ServiceInfo = Data.define(:name, :prefix, :kind, :port, :random_port, :health, :routes, :openapi, :swagger,
                                :scalar, :env, :type, :via, :tabs)

      class ServiceInfo
        Route = Data.define(:verb, :path, :endpoint, :kind)

        # Raw routes (assets) and action labels (the web template's POSTs) are not services' routes.
        LISTED_KINDS = %i[endpoint page].freeze

        OPENAPI_PATH = Boto::App::OPENAPI_PATH
        OPENAPI_PLUGIN = :openapi
        SWAGGER_PLUGIN = :swagger_ui
        SCALAR_PLUGIN = :scalar
        SERVICE = :service
        FRONTEND = :frontend

        # host: the panel request's host, so a service with :hosts accepts the probe as it accepts the panel.
        # origin: where the doc links point (the panel's own mount by default, a gateway or the service's port otherwise).
        def self.build(name, prefix, app, solution_keys, host: nil, origin: prefix)
          new(name: name, prefix: prefix, kind: SERVICE, port: app.port, random_port: random_port?(app),
              health: HealthProbe.check(app, host: host), routes: routes_of(app),
              openapi: "#{origin}#{openapi_path(app)}", swagger: doc_link(app, origin, SWAGGER_PLUGIN),
              scalar: doc_link(app, origin, SCALAR_PLUGIN),
              env: EnvRows.project(app.env, solution_keys), type: nil, via: nil, tabs: nil)
        end

        # A spa served by Vite: no routes nor docs. configuration: its Boto::Configuration, nil without config/plugins.rb.
        def self.frontend(name, prefix, configuration, solution_keys, port:, health:)
          new(name: name, prefix: prefix, kind: FRONTEND, port: port,
              random_port: configuration && random_port?(configuration), health: health, routes: [], openapi: nil,
              swagger: nil, scalar: nil, env: EnvRows.project(configuration&.env, solution_keys), type: nil, via: nil,
              tabs: nil)
        end

        def self.random_port?(app)
          app.env&.source(EnvRows::PORT) == EnvRows::BOTO_RUN_SOURCE
        end

        def self.routes_of(app)
          app.route_labels.select { |label| LISTED_KINDS.include?(label.kind) }.map do |label|
            Route.new(verb: label.verb, path: label.route, endpoint: label.endpoint.name, kind: label.kind)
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

        def ready? = health.status == HealthProbe::READY

        def failing? = health.status == HealthProbe::FAILING
      end
    end
  end
end
