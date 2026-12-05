# frozen_string_literal: true

require "boto/web"

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a client helper (`client def`) must be one expression of the browser subset, or the
      # boot refuses it. Its error names the helper; this only reports it without stopping the check.
      # modules: the Boto::Helper modules of the project's Helpers folder.
      class ClientHelpers
        MESSAGE = "%<project>s: %<error>s"

        def initialize(project:, modules:)
          @project = project
          @modules = modules
        end

        def warnings
          names = @modules.flat_map(&:client_helper_names)
          @modules.flat_map { |mod| mod.client_helper_names.filter_map { problem(mod, _1, names) } }
        end

        private

        def problem(mod, name, names)
          Boto::Web::Compiler::ClientHelper.compile(mod, name, names)
          nil
        rescue Boto::Web::Compiler::Error => error
          format(MESSAGE, project: @project, error: error.message)
        end
      end
    end
  end
end
