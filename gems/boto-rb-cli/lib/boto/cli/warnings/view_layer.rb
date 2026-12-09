# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Failure for `boto check`: a view or a component reaches an operation, repository or model. It must read through
      # its endpoint (call_endpoint, or source on a component), where the endpoint's auth and authorize run. One per use.
      class ViewLayer
        MESSAGE = "%<project>s: %<file>s:%<line>s uses %<constant>s, an operation, repository or model; a view reads " \
                  "through its endpoint (call_endpoint, or source in a component), never that code directly"

        # The web projects among projects, each checked against its own and its refs' layer constants.
        def self.for_projects(projects, plan:, root:)
          projects.select { Boto::Templates.web?(_1.template) }
                  .flat_map { new(project: _1, plan:, root:).warnings }
        end

        def initialize(project:, plan:, root:)
          @project = project
          @plan = plan
          @root = root
        end

        def warnings
          layer.violations(forbidden_constants).map do |violation|
            format(MESSAGE, project: @project.name, file: violation.path, line: violation.line,
                            constant: violation.constant)
          end
        end

        private

        def forbidden_constants
          [@project, *@project.refs.map { @plan.project(_1) }].flat_map do |owner|
            Boto::ViewLayer.new(layout_of(owner), dir: dir_of(owner)).layer_constants(owner.namespace_name)
          end
        end

        def layer = Boto::ViewLayer.new(layout_of(@project), dir: dir_of(@project))

        def layout_of(project) = Boto::ProjectLayout.new(project, dir: dir_of(project))

        def dir_of(project) = File.join(@root, project.path)
      end
    end
  end
end
