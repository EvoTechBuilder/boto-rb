# frozen_string_literal: true

require "json"

module Boto
  module ManagementUi
    class Panel
      # The panel's data as JSON, for /_boto/services.json. Same values as the HTML page.
      module JsonView
        module_function

        def render(page)
          JSON.generate(document(page))
        end

        def document(page)
          { gateway: page.gateway, env: page.env_name, solution_env: page.solution_env.map { |row| row_hash(row) },
            services: page.services.map { |service| service_hash(service, page) } }
        end

        # tabs is listed only for a run's services (the context); the gateway's own panel keeps its shape.
        def service_hash(service, page)
          hash = { name: service.name, prefix: service.prefix, kind: service.kind.to_s, port: service.port,
                   health: { status: service.health.status.to_s, detail: service.health.detail },
                   routes: service.routes.map { |route| route_hash(route) },
                   openapi: service.openapi && page.link(service.openapi),
                   swagger: service.swagger && page.link(service.swagger),
                   scalar: service.scalar && page.link(service.scalar),
                   env: service.env.map { |row| row_hash(row) } }
          service.tabs ? hash.merge(tabs: service.tabs) : hash
        end

        def route_hash(route)
          { method: route.verb, path: route.path, endpoint: route.endpoint, kind: route.kind.to_s }
        end

        def row_hash(row)
          { name: row.name, value: row.value, source: row.source, masked: row.masked }
        end
      end
    end
  end
end
