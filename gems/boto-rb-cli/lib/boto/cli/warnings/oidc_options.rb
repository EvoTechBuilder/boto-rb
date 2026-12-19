# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: an OIDC provider with a setting that works but weakens the login (pkce: false, a
      # leeway above 5 minutes...). The boot prints the same lines; the check lists them per project. Only
      # warns. The entries carry the option's name and the reason, never the secret.
      class OidcOptions
        MESSAGE = "%<project>s: oidc %<provider>s: %<option>s: %<reason>s"

        # plugin: the project's :oidc plugin, or nil when it is not declared or does not boot.
        def initialize(project:, plugin:)
          @project = project
          @plugin = plugin
        end

        def warnings
          return [] unless @plugin

          @plugin.slots.flat_map { |slot| slot.weakened_options.map { warning_for(slot, it) } }
        end

        private

        def warning_for(slot, entry)
          format(MESSAGE, project: @project, provider: slot.name, option: entry.option, reason: entry.reason)
        end
      end
    end
  end
end
