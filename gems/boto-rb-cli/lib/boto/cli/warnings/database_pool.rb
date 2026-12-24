# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # The pool size that the production block of config/database.yml sets, as the boot reads it (5 when the block sets
      # none). nil when the project has no such file, or the database gem is not installed, or the file cannot be read
      # here: the boot reports those.
      class DatabasePool
        CONFIG_FILE = File.join("config", "database.yml")
        DATABASE_GEM = "boto/database"

        def self.of(dir:, env:)
          path = File.join(dir, CONFIG_FILE)
          return unless File.file?(path) && database_gem?

          config = Boto::Database::ConfigFile
          config.load(path, env_name: Gemfiles::GemCheck::PRODUCTION, env: env, project_dir: dir).pool
        rescue StandardError
          nil
        end

        def self.database_gem?
          require DATABASE_GEM
          true
        rescue LoadError
          false
        end
      end
    end
  end
end
