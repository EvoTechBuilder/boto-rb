# frozen_string_literal: true

module Boto
  module Web
    # Called by the core at each boot of a project (Boto::AppExtensions): each view becomes a GET route, the action
    # route POST <base>/_boto/web and the assets under /boto-web/. Stateless, so one instance serves every project.
    class AppExtension
      ACTIONS_PATH = "/_boto/web"
      EVENTS_PATH = "/_boto/web/events"
      # The label of the action and events entries: they share one route, the router never matches them.
      ACTION_ROUTE = ["POST", ACTIONS_PATH].freeze
      EVENTS_ROUTE = ["GET", EVENTS_PATH].freeze
      # The runtime has a folder per concern (runtime/, dom/, net/, template/ruby/): one route per depth.
      ASSETS_PATHS = %w[/boto-web/:file /boto-web/:folder/:file /boto-web/:folder/:subfolder/:file].freeze
      COMPONENTS_PATH = "/boto-web/components/:name"
      APP_CSS_PATH = "/boto-web/#{Stylesheet::FILE}"
      HOOKS_PATH = "/boto-web/hooks/:name"
      PROJECT_ASSETS_PATH = "/boto-web/assets/:name"
      APP_CSS_SOURCE = "application.css"
      HOOKS_FOLDER = "hooks"
      BUILD_FOLDER = "boto-web"
      CSS_TYPE = "text/css; charset=utf-8"
      DEVELOPMENT = "development"
      KIT_HOOKS_PATH = "/boto-web/hooks/:kit/:name"
      # The kits of the gems in the project's Bundler group; an empty list for a project without any.
      DEFAULT_KITS = ->(layout) { UI.for_project(layout.bundle_group, kits: UI.load) }

      # kits: the project's kits, from its layout; a test passes its own.
      def initialize(kits: DEFAULT_KITS)
        @kits = kits
      end

      # A project without a views folder (a webapi in the same process) gets no route and needs no secret key.
      def call(builder)
        layout = builder.project_layout
        return unless File.directory?(layout.views_root)

        kits = @kits.call(layout)
        runtime = Runtime.build(namespace: builder.namespace, env: builder.env, environment: builder.env_name,
                                credentials: builder.credentials, options: builder.options.fetch(:web, {}), layout:,
                                kits:)
        check_sources!(builder, runtime.registry)
        warn_deprecated_inputs!(builder, runtime.registry)
        check_layers!(builder)
        install_actions(builder, runtime)
        install_events(builder, runtime)
        install_views(builder, runtime)
        install_assets(builder, runtime.modules)
        install_project_files(builder, runtime, layout, kits)
        install_project_assets(builder, runtime)
        install_route_labels(builder, runtime.route_labels)
      end

      private

      # Every component's source is checked against the endpoints of this app, before any route is installed.
      def check_sources!(builder, registry)
        checker = SourceCheck.new(builder)
        registry.components.each { checker.call(_1) }
      end

      # `input` still works, so the boot only points at the declarations (development and test only).
      def warn_deprecated_inputs!(builder, registry)
        return unless DeprecatedInputs.checked?(builder.env_name)

        DeprecatedInputs.new(registry.components + registry.views).call
      end

      # Views and components must read through their endpoints: checked in development and test only.
      def check_layers!(builder)
        return unless LayerCheck.checked?(builder.env_name)

        LayerCheck.new(builder.view_layers).call
      end

      # The actions, refresh, block and mount are not routes of the router: their labels are for the metrics.
      def install_route_labels(builder, labels)
        labels.each_route { builder.label("POST", _1, kind: :action) }
      end

      # The project's stylesheet is built once at boot; its hooks are read on request in development only.
      def install_project_files(builder, runtime, layout, kits)
        minify = builder.env_name != DEVELOPMENT
        css = Stylesheet.build(app_css: app_css(layout), registry: runtime.registry,
                               out_dir: File.join(layout.tmp_root, BUILD_FOLDER),
                               tailwind: Tailwind.for_project(minify:), kits:, source_root: layout.source_root)
        reload = builder.env_name == DEVELOPMENT
        builder.raw("GET", APP_CSS_PATH, StaticFile.new(path: css, content_type: CSS_TYPE, reload:).method(:call))
        hooks = Hooks.new(directory: File.join(layout.assets_root, HOOKS_FOLDER), reload:)
        builder.raw("GET", HOOKS_PATH, hooks.method(:call))
        install_kit_hooks(builder, kits, reload:) if kits.any?
      end

      # Only a project with kits gets the route, so a project without kits answers as it did before.
      def install_kit_hooks(builder, kits, reload:)
        builder.raw("GET", KIT_HOOKS_PATH, KitHooks.new(kits:, reload:).method(:call))
      end

      # Static segment routes (hooks/, assets/) win over the runtime's :folder/:file routes, which is checked in tests.
      def install_project_assets(builder, runtime)
        builder.raw("GET", PROJECT_ASSETS_PATH, runtime.assets.method(:call))
      end

      def app_css(layout)
        path = File.join(layout.assets_root, APP_CSS_SOURCE)
        File.file?(path) ? path : nil
      end

      def install_actions(builder, runtime)
        entries = install_view_actions(builder, runtime)
        transport = Transports::Http.new(builder: builder, views: runtime.views, entries: entries)
        builder.raw("POST", ACTIONS_PATH, transport.method(:call))
      end

      # The actions of a view run through its endpoint's declarations, with the action route as their label.
      def install_view_actions(builder, runtime)
        runtime.registry.views.to_h do |view|
          [view, builder.unrouted_entry(ViewAction.for(view, runtime, builder), ACTION_ROUTE)]
        end
      end

      # Only the views with a live part get an entry: their own channels or a component's below them, at any depth.
      def install_events(builder, runtime)
        child_path = ChildPath.new(renderer: runtime.renderer, registry: runtime.registry, layouts: runtime.layouts)
        streams = runtime.registry.views.select { child_path.live_below?(_1) }.to_h do |view|
          [view, builder.unrouted_entry(EventsEndpoint.for(view), EVENTS_ROUTE)]
        end
        live_children = ChildChannels.new(snapshot: runtime.snapshot, child_path:)
        transport = Transports::Sse.new(builder: builder, views: runtime.views, streams: streams,
                                        live_children:)
        builder.raw("GET", EVENTS_PATH, transport.method(:call))
      end

      # The GET of each view: the endpoint answers HTML to a browser through its responder, JSON otherwise.
      def install_views(builder, runtime)
        runtime.registry.views.each do |view|
          builder.attach_view(view.endpoint, PageResponder.new(view:, builder:, runtime:))
        end
      end

      def install_assets(builder, modules)
        assets = Assets.new(modules: modules)
        ASSETS_PATHS.each { |path| builder.raw("GET", path, assets.method(:file)) }
        builder.raw("GET", COMPONENTS_PATH, assets.method(:component))
      end
    end
  end
end
