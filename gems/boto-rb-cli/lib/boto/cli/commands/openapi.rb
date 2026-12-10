# frozen_string_literal: true

require "json"
require "optparse"

module Boto
  module CLI
    module Commands
      class Openapi < Command
        SUMMARY = "Print or write the OpenAPI document of a project"
        USAGE = "Usage: boto openapi <project> [-o FILE] [--api V] [--api-version V]"
        POSITION = 9
        DEFAULT_API_VERSION = "0.1.0"
        API_VERSION_ONLY_MESSAGE = "--api-version only applies to the full document"
        # The API version names are listed in errors, so a project without any says so instead of an empty list.
        NO_API_VERSIONS = "none"
        # Documentation needs the routes, not production secrets, so the app boots as in development.
        ENV_NAME = "development"
        OPTIONS = [
          Option.new(key: :output, flags: %w[-o --output], argument: "FILE",
                     description: "Write the document to FILE instead of stdout"),
          Option.new(key: :api, flags: %w[--api], argument: "V",
                     description: "Document of the API version V only (e.g. v2), with its unversioned endpoints"),
          Option.new(key: :api_version, flags: %w[--api-version], argument: "V",
                     description: "Version written to info.version (default #{DEFAULT_API_VERSION})")
        ].freeze

        def call
          options = parse_options
          plan = solution
          project = named_project(plan, options[:project], explicit: options[:project_explicit])
          boot = Boto::Boot.new(plan, root: cwd)
          emit(JSON.pretty_generate(document(boot, project, options)), options[:output])
          SUCCESS
        ensure
          # Releases the Zeitwerk loaders so the same solution can be booted again in this process.
          boot&.shutdown
        end

        private

        def parse_options
          options = {}
          positional = option_parser(options).parse(argv)
          raise Error, USAGE if positional.size > 1
          raise Error, API_VERSION_ONLY_MESSAGE if options[:api] && options[:api_version]

          project = positional.first || default_project
          raise Error, USAGE unless project

          options.merge(project: project, project_explicit: !positional.empty?)
        rescue OptionParser::ParseError => error
          raise Error, error.message
        end

        def named_project(plan, name, explicit:)
          project = plan.projects.find { |declared| declared.name == name }
          raise Error, self.class.unknown_project_message(name, explicit: explicit) unless project
          raise Error, %(project "#{name}" (#{project.template}) has no endpoints) unless endpoints?(project)

          project
        end

        def endpoints?(project)
          Boto::Templates.http?(project.template)
        end

        # The contract needs no plugin started: no database, no secret read from the environment.
        def document(boot, project, options)
          app = boot.app(project.name, env_name: ENV_NAME, error_output: err, start: false)
          return full_document(app, project, options[:api_version]) unless options[:api]

          version = known_api_version(app, project, options[:api])
          Boto::OpenAPI.generate(app, title: project.name, version: options[:api], api_version: version)
        end

        def full_document(app, project, version)
          Boto::OpenAPI.generate(app, title: project.name, version: version || DEFAULT_API_VERSION)
        end

        # The version symbol (:v2) the app knows, checked before the document is built.
        def known_api_version(app, project, name)
          version = app.api_versions.find { _1.name == name.to_sym }
          return version.name if version

          raise Error, %(unknown API version "#{name}" for #{project.name} (available: #{available_versions(app)}))
        end

        def available_versions(app)
          names = app.api_versions.map { _1.name.to_s }
          names.empty? ? NO_API_VERSIONS : names.join(", ")
        end

        def emit(json, output)
          return out.puts(json) unless output

          File.write(File.expand_path(output, invoked_from), "#{json}\n")
          out.puts "write #{output}"
        rescue SystemCallError => e
          raise Error, "cannot write #{output}: #{e.message}"
        end
      end
    end
  end
end
