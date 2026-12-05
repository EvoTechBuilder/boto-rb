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
    # The views folder loads under Views, and its _components folder under the project's own Components.
    VIEWS_NAMESPACE = :Views
    COMPONENTS_NAMESPACE = :Components
    # Zeitwerk's message for a file that does not define the constant its name implies.
    MISNAMED_FILE = /expected file (?<path>.+) to define constant (?<constant>[\w:]+), but didn't/
    MISNAMED_MIDDLEWARE_MESSAGE = %(project "%<project>s": %<file>s must define %<constant>s ) +
                                  "(0.29 loads the middlewares folder under %<namespace>s)"
    MISNAMED_MIDDLEWARE_FIX = "Fix: rename the class to %<constant>s; references to %<legacy>s keep working, " \
                              "with a warning, until 1.0"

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
    rescue Zeitwerk::NameError => error
      raise misnamed_middleware(error) || error
    end

    # A setup refused before Zeitwerk's own setup (a linked root) has nothing loaded, and Zeitwerk would raise.
    def unload
      @loader.unload if @set_up
    ensure
      @loader.unregister
    end

    # Public for the boot, which also loads constants before the eager load (config/app.rb).
    # Only a middleware file named after the old namespace gets the fix; any other name error stays as Zeitwerk raised it.
    def misnamed_middleware(error)
      match = MISNAMED_FILE.match(error.message)
      return unless match && middleware_file?(match[:path])

      App::BootError.new(misnamed_middleware_message(folder_of(match[:path]), match[:constant]))
    end

    private

    def resolve_namespace(name, parent: Object)
      return parent.const_get(name, false) if parent.const_defined?(name, false)

      parent.const_set(name, Module.new)
    end

    # The source root (the project folder, or its src/) maps its folders to namespaces; the code roots nested in it
    # are skipped there by Zeitwerk.
    def push_dirs
      source_root = @layout.source_root
      @loader.push_dir(source_root, namespace: namespace) if File.directory?(source_root)
      @layout.roots.each { |dir| @loader.push_dir(dir, namespace: root_namespace(dir)) }
    end

    # The kind of the folder decides its namespace: middlewares, views and components get a module of their own.
    def root_namespace(dir)
      case dir
      when @layout.middlewares_root then resolve_namespace(MIDDLEWARES_NAMESPACE, parent: namespace)
      when @layout.views_root then resolve_namespace(VIEWS_NAMESPACE, parent: namespace)
      when @layout.components_root then resolve_namespace(COMPONENTS_NAMESPACE, parent: namespace)
      else namespace
      end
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

    def middleware_file?(path)
      path.start_with?("#{@layout.middlewares_root}#{File::SEPARATOR}")
    end

    def misnamed_middleware_message(file, constant)
      middlewares = "#{@namespace.name}::#{MIDDLEWARES_NAMESPACE}"
      legacy = "#{@namespace.name}::#{constant.delete_prefix("#{middlewares}::")}"
      message = format(MISNAMED_MIDDLEWARE_MESSAGE, project: @project.name, file: file, constant: constant,
                                                    namespace: middlewares)
      "#{message}\n#{format(MISNAMED_MIDDLEWARE_FIX, constant: constant, legacy: legacy)}"
    end
  end
end
