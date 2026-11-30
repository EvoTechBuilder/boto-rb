# frozen_string_literal: true

require "optparse"

module Boto
  module CLI
    module Commands
      class New < Command
        SUMMARY = "Create a new solution"
        TEMPLATE = "solution"
        USAGE = "Usage: boto new <name>"
        POSITION = 1
        DATABASE_KEY = :database
        OPTIONS = [
          Option.new(key: DATABASE_KEY, flags: %w[--database], argument: "DRIVER",
                     description: "Database driver, default sqlite: postgres, sqlite or mysql")
        ].freeze

        def call
          name, driver = arguments
          ensure_available!(name)
          dir = File.join(cwd, name)
          files = Generator.new(Generator.official_dir(TEMPLATE)).generate(dir, locals(name, driver))
          ProjectsGemfile.new(root: dir, projects: []).write(GemfileMerger::HEADER)
          (files + [ProjectsGemfile::FILE_NAME]).sort.each { |file| out.puts "create #{name}/#{file}" }
          out.puts "Next: cd #{name} && boto add webapi api"
          SUCCESS
        end

        private

        def arguments
          values = {}
          name = option_parser(values).parse(argv).first
          raise Error, USAGE if name.nil?

          [validated_name(name), driver_from(values)]
        rescue OptionParser::ParseError => error
          raise Error, error.message
        end

        def validated_name(name)
          raise Error, %(invalid solution name "#{name}") unless Boto::Botofile::NAME_FORMAT.match?(name)

          name
        end

        def driver_from(values)
          value = values.fetch(DATABASE_KEY, Boto::Botofile::DEFAULT_DATABASE.to_s)
          driver = value.to_sym
          return driver if Boto::Botofile::DATABASES.include?(driver)

          raise Error, %(invalid database "#{value}", use one of: #{Boto::Botofile::DATABASES.join(", ")})
        end

        def locals(name, driver)
          { name: name, ruby_version: RUBY_VERSION, boto_version: Boto::CLI::VERSION, database: driver }
        end

        def ensure_available!(name)
          raise Error, %(directory "#{name}" already exists) if File.exist?(File.join(cwd, name))
        end
      end
    end
  end
end
