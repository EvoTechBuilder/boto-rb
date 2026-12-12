# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Boto 3.0 supports only SQLite and PostgreSQL, so a config/database.yml that names MySQL stops working then.
      # The file is read as plain text: its ERB is not run. Only warns; nothing here fails.
      class MysqlDatabase
        CONFIG_FILE = File.join("config", "database.yml")
        MYSQL_URL = %r{\b(?:mysql2?|trilogy)://}
        MYSQL_ADAPTER = /\badapter:\s*["']?(?:mysql2?|trilogy)\b/
        MESSAGE = "%<path>s uses MySQL; Boto 3.0 supports only SQLite and PostgreSQL (see proposal 0071)"

        def initialize(project:, dir:)
          @project = project
          @dir = dir
        end

        def warnings
          return [] unless File.file?(config_path) && mysql?(File.read(config_path))

          [format(MESSAGE, path: File.join(@project.path, CONFIG_FILE))]
        end

        private

        def config_path = File.join(@dir, CONFIG_FILE)

        def mysql?(text) = MYSQL_URL.match?(text) || MYSQL_ADAPTER.match?(text)
      end
    end
  end
end
