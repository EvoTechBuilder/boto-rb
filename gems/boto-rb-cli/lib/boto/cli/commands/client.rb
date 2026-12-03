# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Client < Command
        SUMMARY = "Write the typed API client of frontend projects into src/api/"
        USAGE = "Usage: boto client [project] [--check]"
        POSITION = 16
        OPTIONS = [
          Option.new(key: :check, flags: %w[--check],
                     description: "Only compare: list the out-of-date files and exit 1 when there are any")
        ].freeze
        NOT_FRONTEND = %(project "%s" (%s) is not a frontend; only spa projects have a client)
        NO_FRONTENDS = "No frontend projects in the solution"
        UP_TO_DATE = "Client up to date"
        STALE_HEADER = "Client out of date (run `boto client`):"

        def call
          options = parse_options
          plan = solution
          projects = target_projects(plan, options)
          return report_nothing if projects.empty?

          sync = Frontend::ClientSync.new(root: cwd, solution: plan, err: err)
          options[:check] ? check(sync, projects) : write(sync, projects)
        end

        private

        def parse_options
          options = {}
          positional = option_parser(options).parse(argv)
          raise Error, USAGE if positional.size > 1

          options.merge(name: positional.first || default_project, explicit: !positional.empty?)
        rescue OptionParser::ParseError => error
          raise Error, error.message
        end

        def target_projects(plan, options)
          return frontends(plan) unless options[:name]

          [frontend(plan, options[:name], explicit: options[:explicit])]
        end

        def frontends(plan)
          plan.projects.select { Boto::Templates.frontend?(_1.template) }
        end

        def frontend(plan, name, explicit:)
          project = plan.projects.find { _1.name == name }
          raise Error, self.class.unknown_project_message(name, explicit: explicit) unless project
          raise Error, format(NOT_FRONTEND, name, project.template) unless Boto::Templates.frontend?(project.template)

          project
        end

        def write(sync, projects)
          projects.each do |project|
            sync.write(project.name, dir: cwd)
            out.puts "write #{project.path}/#{Frontend::ClientSync::API_DIR}"
          end
          SUCCESS
        end

        def check(sync, projects)
          stale = projects.flat_map { |project| stale_paths(sync, project) }
          return report_up_to_date if stale.empty?

          err.puts STALE_HEADER
          stale.each { err.puts "  #{_1}" }
          FAILURE
        end

        def stale_paths(sync, project)
          sync.stale(project.name).map { "#{project.path}/#{_1}" }
        end

        def report_up_to_date
          out.puts UP_TO_DATE
          SUCCESS
        end

        def report_nothing
          out.puts NO_FRONTENDS
          SUCCESS
        end
      end
    end
  end
end
