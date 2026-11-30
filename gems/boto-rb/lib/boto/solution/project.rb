# frozen_string_literal: true

module Boto
  class Project < Data.define(:name, :template, :refs, :line, :generators, :ids, :database)
    BUNDLE_GROUP_PREFIX = "boto_project_"
    # Code folders loaded under the project namespace; every tool reads this list.
    CODE_DIRS = %w[endpoints middlewares operations models repositories schemas].freeze
    LEGACY_HTTP_DIR = "services"
    PATH_SEPARATOR = "/"
    WORD_SEPARATOR = "_"

    def initialize(name:, template:, refs:, line:, generators: {}, ids: nil, database: nil)
      super(name: name, template: template, refs: refs, line: line, generators: generators.dup.freeze,
            ids: ids, database: database)
    end

    def self.namespace_for(name)
      name.split(WORD_SEPARATOR).map(&:capitalize).join
    end

    # Nil until the solution fills it in; the Botofile default applies when neither declared it.
    def ids
      super || ::Boto::Botofile::DEFAULT_IDS
    end

    def database
      super || ::Boto::Botofile::DEFAULT_DATABASE
    end

    # Values declared on the project win; the solution fills in the rest.
    def inherit(solution_settings)
      declared = to_h
      self.class.new(**declared.merge(
        ids: declared[:ids] || solution_settings[:ids],
        database: declared[:database] || solution_settings[:database]
      ))
    end

    def path
      [::Boto::Templates.fetch(template).folder, name].join(PATH_SEPARATOR)
    end

    # Where HTTP projects lived before `apps/`; nil for the other templates.
    def legacy_path
      return unless ::Boto::Templates.fetch(template).legacy_services

      [LEGACY_HTTP_DIR, name].join(PATH_SEPARATOR)
    end

    def namespace_name
      self.class.namespace_for(name)
    end

    # Bundler group of the project's gems; the prefix keeps it apart from default, development and test.
    def bundle_group = :"#{BUNDLE_GROUP_PREFIX}#{name}"
  end
end
