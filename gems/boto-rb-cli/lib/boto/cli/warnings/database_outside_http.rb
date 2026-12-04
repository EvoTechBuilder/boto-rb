# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # A project that owns no database never starts :database, so its migrations are never applied and its
      # config/database.yml is never read. Used by `boto db` (the note, or the error for a named project)
      # and by `boto check` (the warning). Only warns; nothing here fails.
      class DatabaseOutsideHttp
        NOTE = "note: "
        SINGLE_COUNT = 1
        MIGRATION_GLOB = "*.rb"
        CONFIG_FILE = File.join("config", "database.yml")
        MOVE_HINT = "      Libraries do not own tables: move it to the project that owns the data."
        MIGRATIONS_MESSAGE = "%<path>s has %<count>s but no :database; it is never applied.\n#{MOVE_HINT}"
        CONFIG_MESSAGE = "%<path>s has config/database.yml but no :database; it is never read.\n#{MOVE_HINT}"

        def initialize(project:, dir:)
          @project = project
          @dir = dir
          @layout = Boto::ProjectLayout.new(project, dir: dir)
        end

        def outside_http? = !Boto::Templates.database?(@project.template)

        # The note `boto db` prints for a project with migrations; nil when there is nothing to say.
        def migrations_note
          return unless outside_http? && migration_files.any?

          NOTE + error_message
        end

        # The explanation for `boto db migrate <project>` on a project that cannot own tables.
        def error_message = format(MIGRATIONS_MESSAGE, path: @project.path, count: migrations_phrase)

        def warnings
          return [] unless outside_http?

          [migrations_note, config_note].compact
        end

        private

        def config_note
          return unless File.file?(File.join(@dir, CONFIG_FILE))

          NOTE + format(CONFIG_MESSAGE, path: @project.path)
        end

        def migration_files
          Dir.glob(MIGRATION_GLOB, base: File.join(@dir, @layout.folder(:migrations)))
        end

        def migrations_phrase
          count = migration_files.size
          "#{count} #{count == SINGLE_COUNT ? "migration" : "migrations"}"
        end
      end
    end
  end
end
