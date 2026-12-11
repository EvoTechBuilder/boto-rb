# frozen_string_literal: true

module Boto
  module Web
    # The components and views of one project, indexed once at boot. Refuses what the browser could not
    # resolve: a selector used twice, a component without a selector, a view under Components.
    class Registry
      COMPONENTS_FOLDER = :Components
      VIEWS_FOLDER = :Views
      MISSING_TEMPLATE = "%<view>s has no template: %<path>s"
      MISSING_ENDPOINT = "%<view>s has no endpoint: %<endpoint>s (the endpoint it mirrors, a Boto::Endpoint)"
      VERSIONED_VIEW = "%<view>s is under a version folder (%<version>s); versions are for JSON endpoints, " \
                       "views have none"

      class << self
        # Views are the Boto::View classes under Views: each one is attached to the endpoint it mirrors (same name, one
        # folder up in the namespace). Components are the Boto::Component classes under Components, plus the ones
        # of the kits the project's gems ship (kits: from UI.for_project).
        def from_namespace(namespace, locator: TemplateLocator.new, kits: [])
          views = classes_in(namespace, VIEWS_FOLDER, Boto::View)
          views.each { attach_endpoint!(_1, namespace) }
          views.each { check_version!(_1, namespace) }
          components = classes_in(namespace, COMPONENTS_FOLDER, Boto::Component) + kits.flat_map { kit_components(_1) }
          new(components:, views:, locator:, kits:)
        end

        private

        # The version is the endpoint's: a view answers no route of its own, so the folder of the endpoint decides.
        def check_version!(view, namespace)
          version = Boto::ApiVersion.of(view.endpoint, namespace)
          raise RegistryError, format(VERSIONED_VIEW, view: view.name, version:) if version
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

        # Nothing until the kit is mounted (see UI.load), so a kit that did not load adds no component.
        def kit_components(kit)
          mod = kit.components_module
          mod ? collect(mod, Boto::Component) : []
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

      attr_reader :components, :views, :locator

      def initialize(components: [], views: [], locator: TemplateLocator.new, kits: [])
        @components = components.dup.freeze
        @views = views.dup.freeze
        @locator = locator
        @kits = kits.dup.freeze
        @views.each { check_template!(_1) }
        @by_selector = index_components(@components)
        freeze
      end

      def component_for(selector) = @by_selector[selector]

      def template_path(klass) = @locator.template(klass)

      private

      def check_template!(view)
        path = template_path(view)
        raise RegistryError, format(MISSING_TEMPLATE, view: view.name, path:) unless File.file?(path)
      end

      def index_components(components)
        components.each_with_object({}) do |klass, index|
          check_component!(klass)
          selector = selector_for(klass)
          check_selector!(index, klass, selector)
          index[selector] = klass
        end.freeze
      end

      # A kit's component answers to the selector its templates write, with the kit's prefix ("tk-card").
      def selector_for(klass)
        kit = kit_for(klass)
        kit ? kit.selector_for(klass.definition.selector) : klass.definition.selector
      end

      def kit_for(klass) = @kits.find { _1.owns?(klass) }

      # A view is a component too: found under Components it would pass for one, so it is refused here.
      def check_component!(klass)
        raise RegistryError, "#{describe(klass)} is a view: views go under Views" if klass < Boto::View
        raise RegistryError, "#{describe(klass)} has no selector" unless klass.definition.selector
      end

      def check_selector!(index, klass, selector)
        return unless index.key?(selector)

        raise RegistryError, "selector \"#{selector}\" is declared twice: " \
                             "#{describe(index.fetch(selector))} and #{describe(klass)}"
      end

      def describe(klass)
        file = klass.name && Object.const_source_location(klass.name).first
        origin = [file || "unknown file", kit_gem(klass)].compact.join(", ")
        "#{klass.name || klass.inspect} (#{origin})"
      end

      def kit_gem(klass)
        kit = kit_for(klass)
        "gem #{kit.gem_name}" if kit
      end
    end
  end
end
