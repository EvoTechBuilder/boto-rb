# frozen_string_literal: true

module Boto
  module Web
    # The components and views of one project, indexed once at boot. Refuses what the browser could not
    # resolve: a selector used twice, a component with a route, a component without a selector.
    class Registry
      COMPONENTS_FOLDER = :Components
      VIEWS_FOLDER = :Views
      MISSING_TEMPLATE = "%<page>s has no template: %<path>s"
      MISSING_ENDPOINT = "%<view>s has no endpoint: %<endpoint>s (the endpoint it mirrors, a Boto::Endpoint)"
      VERSIONED_PAGE = "%<page>s is under a version folder (%<version>s); versions are for JSON endpoints, " \
                       "pages have none"

      class << self
        # Pages are the Boto::PageEndpoint classes anywhere in the project, like its endpoints; components are the
        # Boto::Component classes under Components (a page found there is refused for its route).
        # Views are the Boto::View classes under Views: each one is attached to the endpoint it mirrors (same name, one
        # folder up in the namespace). The registry keeps them with the pages: see #pages and #endpoint_views.
        def from_namespace(namespace, locator: TemplateLocator.new)
          pages = collect(namespace, Boto::PageEndpoint).select(&:route)
          pages.each { check_version!(_1, namespace) }
          endpoint_views = classes_in(namespace, VIEWS_FOLDER, Boto::View)
          endpoint_views.each { attach_endpoint!(_1, namespace) }
          new(components: classes_in(namespace, COMPONENTS_FOLDER, Boto::Component), views: pages + endpoint_views,
              locator:)
        end

        private

        def check_version!(view, namespace)
          version = Boto::ApiVersion.of(view, namespace)
          raise RegistryError, format(VERSIONED_PAGE, page: view.name, version:) if version
        end

        # Shop::Views::Products::Index mirrors Shop::Products::Index.
        def attach_endpoint!(view, namespace)
          relative = view.name.delete_prefix("#{namespace.name}::#{VIEWS_FOLDER}::")
          endpoint = constant_under(namespace, relative)
          unless endpoint.is_a?(Class) && endpoint < Boto::Endpoint
            raise RegistryError, format(MISSING_ENDPOINT, view: view.name, endpoint: "#{namespace.name}::#{relative}")
          end

          view.endpoint = endpoint
        end

        def constant_under(namespace, relative)
          relative.split("::").reduce(namespace) do |mod, part|
            return nil unless mod.is_a?(Module) && mod.const_defined?(part, false)

            mod.const_get(part, false)
          end
        end

        def classes_in(namespace, folder, kind)
          return [] unless namespace.const_defined?(folder, false)

          collect(namespace.const_get(folder, false), kind)
        end

        def collect(mod, kind)
          mod.constants(false).flat_map { |name| found_in(mod, mod.const_get(name, false), kind) }
        end

        def found_in(mod, value, kind)
          case value
          when Class then value < kind ? [value] : []
          when Module then nested?(mod, value) ? collect(value, kind) : []
          else []
          end
        end

        # Only modules named under mod are walked, so an alias to an outer module cannot loop.
        def nested?(mod, value)
          value.name&.start_with?("#{mod.name}::")
        end
      end

      attr_reader :components, :views, :pages, :endpoint_views, :locator

      # views: every view of the project, pages (Boto::PageEndpoint) and endpoint views (Boto::View) alike.
      def initialize(components: [], views: [], locator: TemplateLocator.new)
        @components = components.dup.freeze
        @views = views.dup.freeze
        @pages = @views.select { _1 < Boto::PageEndpoint }.freeze
        @endpoint_views = @views.select { _1 < Boto::View }.freeze
        @locator = locator
        @views.each { check_template!(_1) }
        @by_selector = index_components(@components)
        freeze
      end

      def component_for(selector) = @by_selector[selector]

      def template_path(klass) = @locator.template(klass)

      private

      def check_template!(view)
        path = template_path(view)
        raise RegistryError, format(MISSING_TEMPLATE, page: view.name, path:) unless File.file?(path)
      end

      def index_components(components)
        components.each_with_object({}) do |klass, index|
          check_component!(klass)
          check_selector!(index, klass)
          index[klass.definition.selector] = klass
        end.freeze
      end

      def check_component!(klass)
        raise RegistryError, "#{describe(klass)} has no selector" unless klass.definition.selector
        return unless klass.respond_to?(:route) && klass.route

        raise RegistryError, "#{describe(klass)} has a route (#{klass.route.join(" ")}); components have none, use a page endpoint"
      end

      def check_selector!(index, klass)
        selector = klass.definition.selector
        return unless index.key?(selector)

        raise RegistryError, "selector \"#{selector}\" is declared twice: " \
                             "#{describe(index.fetch(selector))} and #{describe(klass)}"
      end

      def describe(klass)
        file = klass.name && Object.const_source_location(klass.name).first
        "#{klass.name || klass.inspect} (#{file || "unknown file"})"
      end
    end
  end
end
