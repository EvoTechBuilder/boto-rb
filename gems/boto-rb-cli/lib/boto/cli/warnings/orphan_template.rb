# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a template in views/ that no page renders is left over from a page that was moved or
      # removed. The private folders (_layouts, _components) are not pages' templates, so they are never pointed out.
      # Every view and component file counts (with or without an endpoint), read from the files, so it runs without
      # loading the code.
      # Only warns; the check still passes.
      class OrphanTemplate
        MESSAGE = "%<project>s: %<file>s is a template that no page renders (move it beside its page or delete it)"

        def initialize(project:, source:, layout:)
          @project = project
          @source = source
          @layout = layout
        end

        def warnings
          used = @source.view_ruby_files.map { @layout.template_path_for(@source.absolute(_1)) }
          candidates.reject { used.include?(@source.absolute(_1)) }
                    .map { format(MESSAGE, project: @project, file: _1) }
        end

        private

        def candidates = @source.templates.reject { ViewSource.private_path?(_1) }
      end
    end
  end
end
