# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a project declares a job but has no :jobs plugin, so nothing runs the job. Only warns.
      class JobsWithoutPlugin
        PLUGIN = :jobs
        MESSAGE = "%<path>s:%<line>s declares the job %<name>s, but %<project>s has no plugin.use :jobs " \
                  "(add it to config/plugins.rb)"

        # configuration: the project's production Boto::Configuration; nil when it could not be evaluated.
        def initialize(project:, configuration:, declarations:)
          @project = project
          @configuration = configuration
          @declarations = declarations
        end

        def warnings
          first = @declarations.first
          return [] if first.nil? || @configuration.nil? || @configuration.declared?(PLUGIN)

          [format(MESSAGE, path: first.path, line: first.line, name: first.name, project: @project)]
        end
      end
    end
  end
end
