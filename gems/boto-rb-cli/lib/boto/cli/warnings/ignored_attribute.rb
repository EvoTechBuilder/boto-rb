# frozen_string_literal: true

require "boto/web"

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: an attribute on a component's tag that is not one of its props (class, aria-label...)
      # reaches no element, since the component draws its own. registry: the project's components and views.
      class IgnoredAttribute
        MESSAGE = "%<project>s: %<file>s:%<line>d <%<tag>s> ignores %<name>s: it is not a prop of the component; " \
                  "declare the prop, or put the attribute on an element around the tag"

        def initialize(project:, dir:, registry:, helper_names:)
          @project = project
          @dir = dir
          @registry = registry
          @helper_names = helper_names
        end

        def warnings = (@registry.components + @registry.views).flat_map { ignored_in(it) }

        private

        # A template that does not compile is already pointed out by ServerReads.
        def ignored_in(klass)
          path = @registry.template_path(klass)
          analysis = Boto::Web::Compiler::Analysis.new(klass, registry: @registry, path:, helpers: @helper_names)
          analysis.call.ignored_attributes.map do |attr|
            format(MESSAGE, project: @project, file: path.delete_prefix("#{@dir}/"), line: attr.line, tag: attr.tag,
                            name: attr.name)
          end
        rescue Boto::Web::Compiler::Error, SystemCallError
          []
        end
      end
    end
  end
end
