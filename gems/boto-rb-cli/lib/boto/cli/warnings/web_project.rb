# frozen_string_literal: true

require "boto/web"

module Boto
  module CLI
    module Warnings
      # The web warnings of one project. The ones read from its views folder always run; the ones that need the
      # compiler run only when the project's code loads (namespace is nil otherwise, and they are skipped).
      class WebProject
        GEMFILE = "Gemfile"
        HELPERS = :Helpers
        REGISTRY_MESSAGE = "%<project>s: its views and components cannot be listed (%<error>s)"

        # configuration: the production Boto::Configuration for the pub/sub check, nil when unreadable.
        def initialize(project:, dir:, configuration:, namespace: nil)
          @project = project
          @dir = dir
          @configuration = configuration
          @namespace = namespace
        end

        def warnings = [*source_warnings, *loaded_warnings]

        private

        def name = @project.name

        def layout = @layout ||= Boto::ProjectLayout.new(@project, dir: @dir)

        def source = @source ||= ViewSource.new(layout)

        def source_warnings
          [
            ViewRoute.new(project: name, source:).warnings,
            ComponentsFolder.new(project: name, layout:).warnings,
            TailwindInterpolation.new(project: name, source:, gemfile: File.join(@dir, GEMFILE)).warnings,
            SecretState.new(project: name, source:).warnings,
            ViewPubSub.new(project: name, source:, configuration: @configuration).warnings
          ].flatten
        end

        def loaded_warnings
          return [] unless @namespace

          registry = Boto::Web::Registry.from_namespace(@namespace)
          modules = helper_modules
          [
            ServerReads.new(project: name, dir: @dir, registry:, helper_names: modules.flat_map(&:client_helper_names))
                       .warnings,
            ClientHelpers.new(project: name, modules:).warnings
          ].flatten
        rescue Boto::Web::RegistryError => error
          [format(REGISTRY_MESSAGE, project: name, error: error.message)]
        end

        # The Boto::Helper modules of Projeto::Helpers; a module without the extension is refused at boot.
        def helper_modules
          return [] unless @namespace.const_defined?(HELPERS, false)

          helpers = @namespace.const_get(HELPERS, false)
          helpers.constants.map { helpers.const_get(_1) }.grep(Boto::Helper)
        end
      end
    end
  end
end
