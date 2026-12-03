# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warnings for config that still runs but goes away in 1.0: app.use, config/environments/<env>.rb, and plugins
      # whose order changed in 0.26 (they used to run in a fixed order, now they run in declaration order).
      class LegacyPluginConfig
        # Boto::Plugin::ORDER before 0.26. Only used to warn about the change; it goes away in 1.0 with these warnings.
        LEGACY_ORDER = %i[health hosts cors secure_headers sessions csrf openapi swagger_ui scalar auth
                          rate_limit].freeze
        ENVIRONMENT_FILES = File.join("config", "environments", "*.rb")
        USE_MESSAGE = "[boto] %<project>s: uses app.use; move its plugins to config/plugins.rb " \
                      "(Boto::Plugin.configure). app.use is removed in 1.0"
        ENVIRONMENT_FILE_MESSAGE = "[boto] %<project>s: has config/environments/%<env>s.rb; move it to " \
                                   "config/environments/%<env>s/app.rb and plugins.rb. The file form is removed in 1.0"
        ORDER_MESSAGE = "[boto] %<project>s: plugins now run in declaration order (%<current>s), which differs from " \
                        "the order before 0.26 (%<legacy>s); check that it is intended"

        # configuration is nil when the config could not be evaluated: the checks that need it are then skipped.
        def initialize(project:, dir:, configuration: nil)
          @project = project
          @dir = dir
          @configuration = configuration
        end

        def warnings
          [*use_warning, *environment_file_warnings, *order_warning]
        end

        private

        def use_warning
          return [] unless @configuration&.legacy_use?

          [format(USE_MESSAGE, project: @project)]
        end

        def environment_file_warnings
          Dir.glob(File.join(@dir, ENVIRONMENT_FILES)).sort.map do |path|
            format(ENVIRONMENT_FILE_MESSAGE, project: @project, env: File.basename(path, ".rb"))
          end
        end

        def order_warning
          return [] unless @configuration

          declared = @configuration.plugin_classes.select { LEGACY_ORDER.include?(_1.plugin_name) }
          current = scope_order(declared)
          legacy = scope_order(declared.sort_by { LEGACY_ORDER.index(_1.plugin_name) })
          return [] if current == legacy

          [format(ORDER_MESSAGE, project: @project, current: current.join(", "), legacy: legacy.join(", "))]
        end

        # Names grouped by scope (global before endpoint, as the plugins run), keeping the order inside each scope.
        def scope_order(classes)
          Boto::Plugin::SCOPES.flat_map do |scope|
            classes.select { _1.scope == scope }.map(&:plugin_name)
          end
        end
      end
    end
  end
end
