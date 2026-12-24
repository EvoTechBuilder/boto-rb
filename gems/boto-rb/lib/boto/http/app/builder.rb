# frozen_string_literal: true

module Boto
  class App
    # Boot only, for app extensions (a gem that contributes routes, such as boto-rb-web's views). Each extension is
    # called with the builder before the router is compiled: it registers endpoint classes through the catalog's
    # checks and adds raw routes. At request time, #run executes an entry with its plugins, guard and middlewares.
    class Builder
      attr_reader :namespace, :env, :env_name, :options, :project_layout, :view_layers, :credentials, :labels

      # options: the raw settings of each extension, by name (the boot passes { web: app.web options }).
      # project_layout: where the project's folders are; nil when the app is built without a project (tests).
      # view_layers: the ViewLayer::Owner of the project and its refs, the project first (empty without a project).
      # credentials: the project's Boto::Credentials, for the extensions that keep secrets (the snapshot key).
      # labels: the RouteLabels the extensions added, for the metrics; App#route_labels puts the endpoints first.
      def initialize(namespace:, env:, env_name:, options:, catalog:, router:, runner:, in_process:,
                     project_layout: nil, view_layers: [], credentials: nil)
        @namespace = namespace
        @env = env
        @env_name = env_name
        @options = options
        @project_layout = project_layout
        @view_layers = view_layers
        @credentials = credentials
        @catalog = catalog
        @router = router
        @runner = runner
        @in_process = in_process
        @labels = []
      end

      def install(extensions)
        extensions.each { |extension| extension.call(self) }
      end

      # Runs an endpoint of this app in the same process, with the env of a request that passed the caller's plugins.
      # Answers the serialized return (nil without one) or raises the Boto::Error of the call. See InProcessCall.
      def invoke(endpoint_class, env, **params)
        @in_process.invoke(endpoint_class, env, **params)
      end

      # Boot only: the endpoint answers HTML through responder (call(value, env), error(error, env)) when the request
      # prefers it. Its route does not change; see EndpointCatalog#attach_view for the checks.
      def attach_view(endpoint_class, responder)
        @catalog.attach_view(endpoint_class, responder)
      end

      # Boot only: refuses a call from one endpoint to another that would authenticate differently.
      def check_invocable!(from:, to:)
        @in_process.check_invocable!(from: from, to: to)
      end

      # Routed like a discovered endpoint, but not listed in App#endpoints (so not in the OpenAPI document).
      def endpoint(klass, kind: :page)
        entry = @catalog.register_extra(klass)
        verb, route = @catalog.routes.fetch(klass)
        operation = Boto::OpenAPI.operation_id(klass)
        @labels << RouteLabel.new(verb: verb.freeze, route: route.freeze, operation:, kind:, endpoint: klass)
        entry
      end

      # A route a metric is counted under when no endpoint owns it (the actions of the web template).
      def label(verb, route, kind:)
        @labels << RouteLabel.new(verb: verb.freeze, route: route.freeze, operation: nil, kind: kind, endpoint: nil)
      end

      # Boot only: the entry of an endpoint of this app (nil for any other class), to check what an extension declares.
      def endpoint_entry(endpoint_class)
        @catalog.entry_for(endpoint_class)
      end

      # An endpoint run without a route of its own, for an extension's own route to call through #run.
      def unrouted_entry(endpoint, route)
        @catalog.unrouted_entry(endpoint, route)
      end

      # A route answered by a Rack handler. The global plugins still wrap it; no endpoint plugin does.
      def raw(verb, path, handler)
        entry = raw_entry(path, handler)
        @router.add(verb, path, entry)
        label(verb, path, kind: :raw)
        entry
      rescue Router::DuplicateRouteError => e
        raise BootError, "#{verb} #{path}: #{e.message}"
      end

      # The request-time half: the handler of the entry's stack when it has one, else the call with its guard.
      def run(entry, path_params, env)
        env[ROUTE_KEY] = entry.route
        return @runner.call(entry, path_params, env) unless entry.handler

        env[PATH_PARAMS_KEY] = path_params
        entry.handler.call(env)
      end

      private

      def raw_entry(path, handler)
        Entry.new(
          endpoint: nil, status: nil, needs_input: false, needs_query: false, body_schema: nil,
          return_schema: nil, returns_list: false, handler: handler, deprecation: nil, form_files: nil,
          route: path.freeze, guard: nil, events: nil, view: nil, form_body: false, socket: nil
        )
      end
    end
  end
end
