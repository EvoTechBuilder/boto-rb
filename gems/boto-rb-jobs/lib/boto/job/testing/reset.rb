# frozen_string_literal: true

module Boto
  class Job
    module Testing
      # Creates the job tables of each project and empties them. The DDL runs here, before any test transaction: DDL
      # inside one is rolled back with it.
      module Reset
        TABLES = %i[boto_job_steps boto_job_instances boto_job_schedules boto_jobs].freeze
        TEST_ENV = "test"
        ENV_MESSAGE = "Boto::Job::Testing empties the job tables, so it only runs in the test environment " \
                      "(%<project>s was booted in %<env>s)"

        module_function

        # Every project is checked before the first table is touched.
        def call
          Projects.all.each { check_environment!(it) }.map(&:pool).each { prepare(it) }
        end

        def check_environment!(project)
          env = project.plugin.env_name
          return if env == TEST_ENV

          raise Boto::Jobs::Error, format(ENV_MESSAGE, project: project.namespace.name, env:)
        end

        def prepare(pool)
          Boto::Jobs::Schema.apply(pool)
          TABLES.each { pool.execute("DELETE FROM #{it}") }
        end
      end
    end
  end
end
