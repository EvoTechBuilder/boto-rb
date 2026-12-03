# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # The Gemfile lines one database driver needs: boto-rb-data, which reads config/database.yml, and the driver gem.
      module DatabaseGems
        DATA_GEM = "boto-rb-data"
        DATA_REQUIRE = "boto/database"
        DRIVERS = {
          postgres: ["pg", "~> 1.5"],
          sqlite: ["sqlite3", "~> 2.0"],
          mysql: ["mysql2", "~> 0.5"]
        }.freeze

        # Gem name => the Gemfile line that declares it.
        def self.declarations(driver)
          name, requirement = DRIVERS.fetch(driver)
          { DATA_GEM => data_line, name => gem_line(name, requirement) }
        end

        def self.driver_declaration(driver) = gem_line(*DRIVERS.fetch(driver))

        def self.data_declarations = { DATA_GEM => data_line }

        def self.data_line = %(gem "#{DATA_GEM}", "~> #{Boto::CLI::VERSION}", require: "#{DATA_REQUIRE}")

        def self.gem_line(name, requirement) = %(gem "#{name}", "#{requirement}")
      end
    end
  end
end
