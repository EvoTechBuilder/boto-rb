# frozen_string_literal: true

module Boto
  module Web
    # The objects one project shares across its views, built once at boot: the same registry, snapshot key and
    # renderer for every request. In development the snapshot key is generated per process (see Snapshot.build).
    class Runtime
      DEVELOPMENT = "development"

      attr_reader :registry, :views, :renderer, :modules, :dispatcher, :layouts, :project_name, :route_labels,
                  :snapshot, :assets

      # layout: the project's Boto::ProjectLayout (nil in tests): where the templates and the _layouts folder are.
      # kits: the UI kits the project's gems declare (UI.for_project); their components join the registry.
      def self.build(namespace:, env:, environment:, options:, credentials: nil, layout: nil, kits: [],
                     clock: -> { Time.now })
        settings = Settings.new(**options)
        helpers = project_helpers(namespace)
        locator = TemplateLocator.new(layout, kits:)
        scope = ->(klass) { ScopedCss.attribute(klass, locator) }
        registry = Registry.from_namespace(namespace, locator:, kits:)
        route_labels = RouteLabels.new(registry:, namespace:)
        snapshot = Snapshot.build(env: env, environment: environment, credentials: credentials,
                                  ttl: settings.snapshot_ttl, clock: clock)
        renderer = Renderer.new(snapshot: snapshot, registry: registry, scope: scope, helpers: helpers.modules,
                                client_helper_names: helpers.client_helper_names)
        layouts = Layouts.load(dir: layout&.layouts_root, helpers: renderer.helpers, registry:)
                         .tap { _1.check!(registry.views) }
        new(registry: registry, views: ViewLoader.new(snapshot: snapshot, registry: registry), renderer: renderer,
            modules: Modules.new(registry: registry, scope: scope, client_helpers: helpers.client_helpers),
            dispatcher: Dispatcher.new(snapshot: snapshot, renderer: renderer, registry: registry, layouts: layouts,
                                        route_labels:),
            layouts: layouts, project_name: namespace.name.freeze, route_labels:, snapshot: snapshot,
            assets: build_assets(layout:, environment:))
      end

      # The project's src/assets folder; reloaded on each request in development.
      def self.build_assets(layout:, environment:)
        ProjectAssets.new(directory: layout&.assets_root, reload: environment == DEVELOPMENT)
      end

      # The helper modules of Projeto::Helpers, when the project has them.
      def self.project_helpers(namespace)
        return ProjectHelpers.new([]) unless namespace.const_defined?(:Helpers, false)

        ProjectHelpers.from(namespace.const_get(:Helpers, false))
      end

      def initialize(registry:, views:, renderer:, modules:, dispatcher:, layouts:, project_name:, route_labels:,
                     snapshot:, assets:)
        @registry = registry
        @snapshot = snapshot
        @assets = assets
        @views = views
        @renderer = renderer
        @modules = modules
        @dispatcher = dispatcher
        @layouts = layouts
        @project_name = project_name
        @route_labels = route_labels
        freeze
      end
    end
  end
end
