# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Check < Command
        # Warnings and failures about the jobs of a solution: the pool that their queues need, the projects that declare
        # jobs without the :jobs plugin, and the jobs that another project enqueues.
        class JobWarnings
          def initialize(scope)
            @scope = scope
          end

          # A job's queue is in the database of its own project, so a pool smaller than its queues makes jobs wait.
          def pool
            @scope.http_projects.flat_map { pool_warnings(it) }
          end

          def without_plugin
            @scope.ruby_projects.flat_map { without_plugin_warnings(it) }
          end

          # A failure, not a warning: returned with the failures of the run, so the check exits with 1.
          def cross_project
            @scope.ruby_projects.flat_map { cross_project_failures(it) }
          end

          private

          def pool_warnings(project)
            pool = Warnings::DatabasePool.of(dir: @scope.dir(project), env: @scope.env)
            Warnings::JobsPool.new(project: project.name, configuration: @scope.configuration(project.name),
                                   pool: pool).warnings
          end

          def without_plugin_warnings(project)
            Warnings::JobsWithoutPlugin.new(project: project.name, configuration: @scope.configuration(project.name),
                                            declarations: index(project).declarations).warnings
          end

          def cross_project_failures(project)
            Warnings::JobsCrossProject.new(project: project, projects: @scope.plan.projects,
                                           enqueues: index(project).enqueues, owners: owners).failures
          end

          # The project of each job class in the solution, read from every project's code once per run.
          def owners
            @owners ||= @scope.plan.projects.each_with_object({}) do |project, owners|
              index(project).declarations.each { owners[it.name] = project.name }
            end
          end

          def index(project)
            @indexes ||= {}
            @indexes[project.name] ||= Warnings::JobIndex.new(project: project, dir: @scope.dir(project),
                                                              layout: @scope.layout(project))
          end
        end
      end
    end
  end
end
