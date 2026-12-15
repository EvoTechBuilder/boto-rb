# frozen_string_literal: true

module Boto
  class Botofile
    class InvalidError < StandardError; end

    NAME_FORMAT = /\A[a-z][a-z0-9_]*\z/
    DEFAULT_PATH = "Botofile"
    FIRST_LINE = 1
    GENERATOR_OPTIONS = %i[tests].freeze
    BOOLEAN_VALUES = [true, false].freeze
    IDS = %i[integer uuid_v7 uuid_v4].freeze
    DATABASES = %i[postgres sqlite].freeze
    DEFAULT_IDS = :integer
    DEFAULT_DATABASE = :sqlite
    # The management UI runs in production as a service of its own, deployed by name (not a project of the solution).
    MANAGEMENT_UI_PROJECT = "management-ui"

    def self.load(path)
      parse(File.read(path, encoding: Encoding::UTF_8), path: path)
    end

    def self.parse(source, path: DEFAULT_PATH)
      dsl = DSL.new(path)
      dsl.instance_eval(source, path, FIRST_LINE)
      dsl.to_solution
    end

    def self.invalid!(path, line, message)
      location = line ? "#{path}:#{line}" : path
      ::Kernel.raise InvalidError, "#{location}: #{message}"
    end

    # BasicObject keeps the Botofile's visible surface down to `solution` and `project`.
    class DSL < BasicObject
      FRONTEND_NOT_HTTP = %(%s "%s" can only reference HTTP projects, "%s" is %s)
      FRONTEND_GATEWAY = %(%s "%s" cannot reference the gateway "%s": reference its services)
      RESERVED_PROJECTS = {
        "boto" => %(project "boto" is reserved: spas keep their telemetry agent in src/api/boto/),
        MANAGEMENT_UI_PROJECT => (%(project "management-ui" is reserved: it names the management UI service ) +
                                  "that `boto deploy` runs in production").freeze
      }.freeze

      def initialize(path)
        @path = path
        @solution_name = nil
        @settings = ::Boto::Botofile::Settings.new(path)
        @projects = []
      end

      def generators(tests:)
        line = ::Kernel.caller_locations(1, 1).first.lineno
        @settings.declare_generators({ tests: tests }, line)
        nil
      end

      def ids(value)
        @settings.declare(:ids, value, ::Kernel.caller_locations(1, 1).first.lineno)
        nil
      end

      def database(value)
        @settings.declare(:database, value, ::Kernel.caller_locations(1, 1).first.lineno)
        nil
      end

      def time_zone(name, database: nil)
        @settings.declare_time_zone(name, database, ::Kernel.caller_locations(1, 1).first.lineno)
        nil
      end

      def solution(name)
        line = ::Kernel.caller_locations(1, 1).first.lineno
        invalid!("solution declared twice", line) if @solution_name
        name = frozen_string(name)
        invalid!(%(invalid solution name "#{name}"), line) unless ::Boto::Botofile::NAME_FORMAT.match?(name)
        @solution_name = name
        nil
      end

      def project(name, template:, refs: [], generators: nil, paths: nil, &block)
        line = ::Kernel.caller_locations(1, 1).first.lineno
        name = frozen_string(name)
        refs = normalize_refs(refs)
        check_project(name, template, refs, line)
        settings = project_settings(generators: generators, paths: paths, block: block, line: line)
        @projects << ::Boto::Project.new(name: name, template: template, refs: refs, line: line, **settings)
        nil
      end

      def to_solution
        invalid!("solution name is missing") unless @solution_name
        check_references
        settings = @settings.to_h
        projects = @projects.map { |project| project.inherit(settings) }
        solution = ::Boto::Solution.new(name: @solution_name, projects: projects, **settings)
        solution.topological_order
        solution
      rescue ::Boto::Solution::CycleError => e
        invalid!(e.message)
      end

      private

      def invalid!(message, line = nil)
        ::Boto::Botofile.invalid!(@path, line, message)
      end

      def frozen_string(value)
        value.to_s.dup.freeze
      end

      def normalize_refs(refs)
        ::Kernel.Array(refs).map { |ref| frozen_string(ref) }.freeze
      end

      # The keywords and a `do ... end` block both feed the same settings, so declaring both is a duplicate.
      def project_settings(generators:, paths:, block:, line:)
        settings = ::Boto::Botofile::Settings.new(@path)
        settings.declare_generators(generators, line) unless generators.nil?
        settings.declare_paths(paths, line) unless paths.nil?
        ::Boto::Botofile::ProjectOptions.new(settings).instance_eval(&block) if block
        settings.to_h
      end

      def check_project(name, template, refs, line)
        reserved = RESERVED_PROJECTS[name]
        invalid!(reserved, line) if reserved
        invalid!(%(invalid project name "#{name}"), line) unless ::Boto::Botofile::NAME_FORMAT.match?(name)
        invalid!(::Boto::Templates.unknown_message(template), line) unless ::Boto::Templates.key?(template)
        invalid!(%(duplicate project "#{name}"), line) if declared?(name)
        invalid!(%(project "#{name}" references itself), line) if refs.include?(name)
        duplicate = refs.find { |ref| refs.count(ref) > 1 }
        invalid!(%(duplicate reference "#{duplicate}"), line) if duplicate
        check_namespace(name, line)
      end

      def declared?(name)
        @projects.any? { |project| project.name == name }
      end

      # Different names can map to the same Ruby namespace (foo_bar and foo__bar both give FooBar).
      def check_namespace(name, line)
        namespace = ::Boto::Project.namespace_for(name)
        owner = @projects.find { |project| project.namespace_name == namespace }
        return unless owner

        invalid!(%(project "#{name}" has the same namespace #{namespace} as project "#{owner.name}"), line)
      end

      def check_references
        names = @projects.map(&:name)
        @projects.each do |project|
          unknown = project.refs.find { |ref| !names.include?(ref) }
          invalid!(%(unknown reference "#{unknown}"), project.line) if unknown
          check_frontend_refs(project) if ::Boto::Templates.frontend?(project.template)
        end
      end

      # Runs after every project is declared, so a reference declared below the frontend is checked too.
      def check_frontend_refs(project)
        project.refs.each do |ref|
          target = @projects.find { |other| other.name == ref }
          check_frontend_ref(project, target)
        end
      end

      # A frontend only consumes HTTP APIs; the gateway only routes to its services, so it is refused too.
      def check_frontend_ref(project, target)
        unless ::Boto::Templates.http?(target.template)
          message = ::Kernel.format(FRONTEND_NOT_HTTP, project.template, project.name, target.name, target.template)
          invalid!(message, project.line)
        end
        return unless ::Boto::Templates.mounts_refs?(target.template)

        invalid!(::Kernel.format(FRONTEND_GATEWAY, project.template, project.name, target.name), project.line)
      end
    end
    private_constant :DSL
  end
end
