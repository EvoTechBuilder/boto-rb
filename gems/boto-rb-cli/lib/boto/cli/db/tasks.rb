# frozen_string_literal: true

module Boto
  module CLI
    module Db
      # Runs the migrations of the projects that declare :database, for `boto db` and `boto test`.
      # Only the configuration is read to find the URL: the plugin is never started, because its
      # table check would fail before the first migration has run.
      class Tasks
        LIBRARY = "boto/database"
        PLUGIN = :database

        def initialize(plan, boot:, root:, env_name:)
          @plan = plan
          @boot = boot
          @root = root
          @env_name = env_name
        end

        def database?(name)
          !plugin_for(name).nil?
        end

        # Each method returns the file names it touched, in the order they were applied or undone.
        def migrate(name) = with_migrator(name, &:migrate)

        def rollback(name, steps:) = with_migrator(name) { _1.rollback(steps: steps) }

        def status(name) = with_migrator(name, &:status)

        private

        # Built once per project: building it again would repeat the deprecation warning of an url: option.
        def plugin_for(name)
          @plugins ||= {}
          @plugins.fetch(name) { @plugins[name] = @boot.configuration(name, env_name: @env_name).build_only(PLUGIN) }
        end

        def with_migrator(name)
          database = plugin_for(name).open_connection
          yield Boto::Database::Migrator.new(database, migrations_dir(name))
        ensure
          database&.disconnect
        end

        def migrations_dir(name)
          project = @plan.project(name)
          dir = File.join(@root, project.path)
          File.join(dir, Boto::ProjectLayout.new(project, dir: dir).folder(:migrations))
        end
      end
    end
  end
end
