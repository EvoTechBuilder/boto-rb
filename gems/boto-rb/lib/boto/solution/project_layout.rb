# frozen_string_literal: true

module Boto
  # Where a project's code lives: the default folders, or the ones its `paths:` declares.
  class ProjectLayout
    # Migrations are read by the database tools, never loaded as code.
    CODE_KINDS = (::Boto::Project::DEFAULT_PATHS.keys - %i[migrations]).freeze
    IGNORE_OPTION = :ignore
    RUBY_FILES = "*.rb"
    RUBY_TREE = "**/*.rb"
    HIDDEN_PREFIX = "."

    def initialize(project, dir:)
      @project = project
      @dir = dir
    end

    def folder(kind)
      @project.paths.fetch(kind) { ::Boto::Project::DEFAULT_PATHS.fetch(kind) }
    end

    def roots
      CODE_KINDS.map { |kind| absolute(folder(kind)) }.select { |path| File.directory?(path) }
    end

    def middlewares_root = absolute(folder(:middlewares))

    # Migrations define no constant, so a declared migrations folder outside db/ must not be loaded as code.
    def ignored
      reserved_paths + ignore_paths + root_ruby_files + [absolute(folder(:migrations))]
    end

    # Top-level folders loaded as namespaces or as the parent of a root.
    def source_dirs
      excluded = ignored
      children_dirs.reject { |name| name.start_with?(HIDDEN_PREFIX) || excluded.include?(absolute(name)) }.sort
    end

    # True when the folder (relative to the project) holds Ruby files at any depth.
    def ruby_files?(folder)
      !Dir.glob(RUBY_TREE, base: absolute(folder)).empty?
    end

    private

    def absolute(relative)
      File.join(@dir, relative)
    end

    def reserved_paths
      ::Boto::Project::RESERVED_DIRS.map { |name| absolute(name) }
    end

    def ignore_paths
      @project.paths.fetch(IGNORE_OPTION, []).map { |folder| absolute(folder) }
    end

    def root_ruby_files
      Dir.glob(RUBY_FILES, base: @dir).map { |name| absolute(name) }
    end

    def children_dirs
      return [] unless File.directory?(@dir)

      Dir.children(@dir).select { |name| File.directory?(absolute(name)) }
    end
  end
end
