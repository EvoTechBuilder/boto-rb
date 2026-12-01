# frozen_string_literal: true

require "zeitwerk"

module Boto
  # Loads one project's code directly under its namespace, using a Zeitwerk loader of its own so each
  # project can be set up and unloaded independently.
  class ProjectLoader
    ESCAPE_MESSAGE = %(project "%<project>s": %<folder>s resolves outside the project folder (symbolic link?))
    ESCAPE_FIX = "Fix: replace the link with the real folder inside the project"
    # The middlewares folder loads under this module of the project, so its files are `Project::Middlewares::X`.
    MIDDLEWARES_NAMESPACE = :Middlewares

    attr_reader :namespace

    def initialize(project, root:)
      @project = project
      @project_dir = File.join(root, project.path)
      @layout = ProjectLayout.new(project, dir: @project_dir)
      @namespace = resolve_namespace(project.namespace_name)
      @loader = Zeitwerk::Loader.new
      @loader.tag = project.name
      # Without it Zeitwerk does not track what it loads, so unload would leave the constants and files behind
      # (a failed boot would leak them, and the dev reload would keep serving the old code).
      @loader.enable_reloading
      @set_up = false
    end

    def setup
      return self if @set_up

      verify_roots_inside_project
      @loader.ignore(*@layout.ignored)
      push_dirs
      @namespace.extend(LegacyMiddlewareAliases)
      @loader.setup
      @set_up = true
      self
    end

    def eager_load
      setup
      @loader.eager_load
      self
    end

    # A setup refused before Zeitwerk's own setup (a linked root) has nothing loaded, and Zeitwerk would raise.
    def unload
      @loader.unload if @set_up
    ensure
      @loader.unregister
    end

    private

    def resolve_namespace(name, parent: Object)
      return parent.const_get(name, false) if parent.const_defined?(name, false)

      parent.const_set(name, Module.new)
    end

    # The project folder maps its folders to namespaces; the code roots nested in it are skipped there by Zeitwerk.
    def push_dirs
      @loader.push_dir(@project_dir, namespace: namespace) if File.directory?(@project_dir)
      @layout.roots.each { |dir| @loader.push_dir(dir, namespace: root_namespace(dir)) }
    end

    # The kind of the folder decides its namespace: only the middlewares folder gets a module of its own.
    def root_namespace(dir)
      return namespace unless dir == @layout.middlewares_root

      resolve_namespace(MIDDLEWARES_NAMESPACE, parent: namespace)
    end

    def verify_roots_inside_project
      real_project_dir = File.realpath(@project_dir) if File.directory?(@project_dir)
      loaded_dirs.each do |dir|
        next if File.realpath(dir).start_with?("#{real_project_dir}#{File::SEPARATOR}")

        raise App::BootError, format(ESCAPE_MESSAGE, project: @project.name, folder: folder_of(dir)) + "\n#{ESCAPE_FIX}"
      end
    end

    # Roots and the extra top-level folders: a link to code outside the project would get past the isolation check.
    def loaded_dirs
      @layout.roots + @layout.source_dirs.map { |name| File.join(@project_dir, name) }
    end

    def folder_of(dir)
      dir.delete_prefix("#{@project_dir}#{File::SEPARATOR}")
    end
  end
end
