# frozen_string_literal: true

module Boto
  module CLI
    module Db
      # What `boto add` writes for the database of an HTTP project: config/database.yml for the driver its
      # solution declares.
      class Setup
        TEMPLATES_FOLDER = "database"

        def initialize(solution:, project:, driver:)
          @solution = solution
          @project = project
          @driver = driver
        end

        def gems = Gemfiles::DatabaseGems.declarations(@driver)

        def generate(target_dir)
          source = Generators::Base.official_dir(File.join(TEMPLATES_FOLDER, @driver.to_s))
          Generators::Base.new(source).generate(target_dir, solution: @solution, name: @project)
        end
      end
    end
  end
end
