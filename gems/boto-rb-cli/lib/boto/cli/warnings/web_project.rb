# frozen_string_literal: true

require "boto/web"

module Boto
  module CLI
    module Warnings
      # The web warnings of one project. The ones read from its files always run; the ones that need the compiler
      # (and the templates the loaded pages render) run only when the project's code loads (namespace is nil
      # otherwise, and they are skipped).
      class WebProject
        GEMFILE = "Gemfile"
        HELPERS = :Helpers
        REGISTRY_MESSAGE = "%<project>s: its views and components cannot be listed (%<error>s)"
        KITS_MESSAGE = "%<project>s: ui kits: %<kits>s"

        # configuration: the production Boto::Configuration for the pub/sub check, nil when unreadable.
        # kits: the UI kits the project's Gemfile declares, as the boot lists them; the registry takes them too.
        def initialize(project:, dir:, configuration:, namespace: nil, kits: [])
          @project = project
          @dir = dir
          @configuration = configuration
          @namespace = namespace
          @kits = kits
        end

        def warnings = [*kit_lines, *source_warnings, *loaded_warnings]

        # A registry that does not build (a selector used twice, say) stops the boot, so the check fails on it too.
        def failures
          return [] unless @namespace

          registry
          @registry_error ? [format(REGISTRY_MESSAGE, project: name, error: @registry_error.message)] : []
        end

        private

        def name = @project.name

        def layout = @layout ||= Boto::ProjectLayout.new(@project, dir: @dir)

        def source = @source ||= ViewSource.new(layout, dir: @dir)

        def kit_lines
          return [] if @kits.empty?

          [format(KITS_MESSAGE, project: name, kits: @kits.map { kit_label(it) }.join(", "))]
        end

        def kit_label(kit)
          details = [kit.gem_name, kit.prefix && "prefix #{kit.prefix}"].compact.join(", ")
          "#{kit.name} (#{details})"
        end

        def source_warnings
          [
            ViewRoute.new(project: name, source:).warnings,
            TailwindInterpolation.new(project: name, source:, gemfile: File.join(@dir, GEMFILE)).warnings,
            SecretState.new(project: name, source:).warnings,
            DeprecatedInput.new(project: name, source:).warnings,
            ViewPubSub.new(project: name, source:, configuration: @configuration).warnings,
            OrphanTemplate.new(project: name, source:, layout:).warnings,
            UnservedAsset.new(project: name, dir: @dir, layout:).warnings
          ].flatten
        end

        def loaded_warnings
          return [] unless @namespace && registry

          modules = helper_modules
          templates = { project: name, dir: @dir, registry:, helper_names: modules.flat_map(&:client_helper_names) }
          [
            ServerReads.new(**templates).warnings,
            IgnoredAttribute.new(**templates).warnings,
            ClientHelpers.new(project: name, modules:).warnings
          ].flatten
        end

        # Memoized, nil when the registry does not build: the error is kept for failures.
        def registry
          @registry = load_registry unless defined?(@registry)
          @registry
        end

        def load_registry
          Boto::Web::Registry.from_namespace(@namespace, locator: Boto::Web::TemplateLocator.new(layout, kits: @kits),
                                                         kits: @kits)
        rescue Boto::Web::RegistryError => e
          @registry_error = e
          nil
        end

        # The Boto::Helper modules of Projeto::Helpers; a module without the extension is refused at boot.
        def helper_modules
          return [] unless @namespace.const_defined?(HELPERS, false)

          helpers = @namespace.const_get(HELPERS, false)
          helpers.constants.map { helpers.const_get(it) }.grep(Boto::Helper)
        end
      end
    end
  end
end
