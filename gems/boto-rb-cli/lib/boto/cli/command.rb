# frozen_string_literal: true

require "optparse"

module Boto
  module CLI
    class Command
      SUCCESS = 0
      FAILURE = 1
      BOTOFILE_NAME = "Botofile"
      PROJECT_VARIABLE = "BOTO_PROJECT"
      HELP_INDENT = "  "
      HELP_GAP = "   "
      OPTIONS = [].freeze
      # new and plugin create files in the folder typed by the user; the other commands run from the solution root.
      USES_INVOKED_DIR = false

      # flags: names in display order, the last one is the long form the parser switch uses.
      # given: the value a switch without argument stores (e.g. false for --no-reload).
      Option = Data.define(:key, :flags, :description, :argument, :type, :given) do
        def initialize(key:, flags:, description:, argument: nil, type: nil, given: true)
          super
        end

        def label = [flags.join(", "), argument].compact.join(" ")

        def switches = [*flags[0...-1], [flags.last, argument].compact.join(" ")]
      end

      attr_reader :argv, :out, :err, :cwd

      def self.position = self::POSITION

      def self.options = self::OPTIONS

      # Returns the text without a trailing newline, so the caller decides how to print it.
      def self.help
        sections = [self::USAGE, self::SUMMARY]
        sections << options_help if options.any?
        sections.join("\n\n")
      end

      def self.options_help
        rows = options.map { |option| [option.label, option.description] }
        width = rows.map { |label, _| label.size }.max
        lines = rows.map { |label, text| "#{HELP_INDENT}#{label.ljust(width)}#{HELP_GAP}#{text}" }
        ["Options:", *lines].join("\n")
      end

      # The message says where the name came from when BOTO_PROJECT supplied it.
      def self.unknown_project_message(name, explicit:)
        source = " (from #{PROJECT_VARIABLE})" unless explicit
        %(unknown project "#{name}"#{source})
      end

      # invoked_from: the folder the user typed the command in, when it differs from cwd (the solution root).
      def initialize(argv, out:, err:, cwd:, env: ENV, invoked_from: nil)
        @argv = argv
        @out = out
        @err = err
        @cwd = cwd
        @env = env
        @invoked_from = invoked_from || cwd
      end

      def call
        raise NotImplementedError, "#{self.class} must implement #call"
      end

      private

      attr_reader :env, :invoked_from

      # Commands that take a project use it when the arguments do not name one: the folder's project first.
      def default_project = project_from_folder || project_from_environment

      def project_from_folder
        return if invoked_from == cwd

        Workspace::SolutionRoot.project_for(solution.projects, root: cwd, dir: invoked_from)
      end

      def project_from_environment
        value = env[PROJECT_VARIABLE]
        value unless value.nil? || value.empty?
      end

      def http_template_names = Boto::Templates.all.select(&:http).map(&:name)

      def solution
        loaded = Botofile.load(solution_file)
        Boto::Layout.check!(loaded, root: cwd)
        loaded
      end

      # Named apart from Add#botofile_path, which Add uses for a Botofile that may not exist yet.
      def solution_file
        path = File.join(cwd, BOTOFILE_NAME)
        raise Error, "Botofile not found in #{invoked_from} or its parents" unless File.file?(path)

        path
      end

      # Builds the parser from the command's OPTIONS, so the parser and the help cannot diverge.
      def option_parser(values)
        OptionParser.new do |parser|
          parser.banner = self.class::USAGE
          self.class.options.each { |option| add_option(parser, option, values) }
        end
      end

      def add_option(parser, option, values)
        args = [*option.switches, option.type].compact
        parser.on(*args) { |value| values[option.key] = option.argument ? value : option.given }
      end
    end
  end
end
