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
        USES_INVOKED_DIR = true
        DATABASE_KEY = :database
        DEV_CONTAINER_KEY = :dev_container
        DEV_CONTAINER_DIR = ".devcontainer"
        DEV_CONTAINER_BASE = "dev_container/base"
        DEV_CONTAINER_COMPOSE = "dev_container/compose"
        OPTIONS = [
          Option.new(key: DATABASE_KEY, flags: %w[--database], argument: "DRIVER",
                     description: "Database driver, default sqlite: postgres, sqlite or mysql"),
          Option.new(key: DEV_CONTAINER_KEY, flags: %w[--dev-container],
                     description: "Add a dev container (.devcontainer/) with Ruby and the database")
        ].freeze

        def call
          name, driver, dev_container = arguments
          ensure_available!(name)
          dir = File.join(cwd, name)
          context = locals(name, driver)
          files = Generators::Base.new(Generators::Base.official_dir(TEMPLATE)).generate(dir, context)
          files += dev_container_files(dir, context) if dev_container
          Gemfiles::ProjectsGemfile.new(root: dir, projects: []).write(Gemfiles::GemfileMerger::HEADER)
          (files + [Gemfiles::ProjectsGemfile::FILE_NAME]).sort.each { |file| out.puts "create #{name}/#{file}" }
          out.puts "Next: cd #{name} && boto add webapi api"
          SUCCESS
        end

        private

        def arguments
          values = {}
          name = option_parser(values).parse(argv).first
          raise Error, USAGE if name.nil?

          [validated_name(name), driver_from(values), values.key?(DEV_CONTAINER_KEY)]
        rescue OptionParser::ParseError => error
          raise Error, error.message
        end

        def dev_container_files(dir, locals)
          target = File.join(dir, DEV_CONTAINER_DIR)
          templates = [DEV_CONTAINER_BASE]
          templates << DEV_CONTAINER_COMPOSE unless locals[:database] == :sqlite
          templates.flat_map do |template|
            Generators::Base.new(Generators::Base.official_dir(template)).generate(target, locals)
                     .map { |file| File.join(DEV_CONTAINER_DIR, file) }
          end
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
