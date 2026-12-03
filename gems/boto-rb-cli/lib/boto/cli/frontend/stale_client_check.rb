# frozen_string_literal: true

module Boto
  module CLI
    module Frontend
      # Problem for `boto check`: the src/api/ of a spa differs from the OpenAPI of its references (proposta 0040),
      # so the frontend would build against an old contract. The check fails and `boto client` writes the folder again.
      class StaleClientCheck
        MESSAGE = "%<project>s: src/api/ is out of date with the API of its references:\n%<files>s\n" \
                  "Fix: boto client %<project>s"
        INDENT = "  "

        # sync: a ClientSync, whose document_for decides where the OpenAPI documents come from.
        def initialize(project:, sync:)
          @project = project
          @sync = sync
        end

        def problems
          files = @sync.stale(@project.name)
          return [] if files.empty?

          [format(MESSAGE, project: @project.name, files: listed(files))]
        end

        private

        def listed(files)
          files.map { "#{INDENT}#{File.join(@project.path, _1)}" }.join("\n")
        end
      end
    end
  end
end
