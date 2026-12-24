# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Failure for `boto check`: each project has its own database, and so its own job queue. A job of another project
      # runs in no queue that project reads, so the call has to go through an endpoint or an event of that project.
      class JobsCrossProject
        MESSAGE = "%<path>s:%<line>s enqueues %<constant>s, a job of %<owner>s: each project has its own queue, so " \
                  "call an endpoint or publish an event of %<owner>s instead"
        NAMESPACE_SEGMENT = "::Jobs::"

        # project: the project whose code is read; projects: all of the solution, which name the owners of a namespace;
        # enqueues: the perform_later calls of the project; owners: the project of each job class it declares.
        def initialize(project:, projects:, enqueues:, owners:)
          @project = project
          @projects = projects
          @enqueues = enqueues
          @owners = owners
        end

        def failures
          @enqueues.filter_map { failure(it) }
        end

        private

        def failure(enqueue)
          owner = owner_of(enqueue.constant)
          return if owner.nil? || owner == @project.name

          format(MESSAGE, path: enqueue.path, line: enqueue.line, constant: enqueue.constant, owner: owner)
        end

        def owner_of(constant) = @owners.fetch(constant) { namespace_owner(constant) }

        def namespace_owner(constant)
          return unless constant.include?(NAMESPACE_SEGMENT)

          @projects.find { constant.start_with?("#{it.namespace_name}::") }&.name
        end
      end
    end
  end
end
