# frozen_string_literal: true

module Boto
  # Where a project's code lives: the default folders, or the ones its `paths:` declares.
  # A project with a src/ folder keeps its code there (layout src), except frontend templates,
  # whose src/ is TypeScript that the Ruby loader must not see.
  class ProjectLayout
    # Migrations are read by the database tools, never loaded as code.
    CODE_KINDS = (::Boto::Project::DEFAULT_PATHS.keys - %i[migrations]).freeze
    CODE_FOLDERS = ::Boto::Project::DEFAULT_PATHS.values_at(*CODE_KINDS).freeze
    MIGRATIONS_KIND = :migrations
    SRC_FOLDER = "src"
    SRC_PREFIX = "#{SRC_FOLDER}/"
    IGNORE_OPTION = :ignore
    RUBY_FILES = "*.rb"
    RUBY_TREE = "**/*.rb"
    HIDDEN_PREFIX = "."
    VIEWS_KIND = :views
    COMPONENTS_FOLDER = "_components"
    LAYOUTS_FOLDER = "_layouts"
    ASSETS_FOLDER = "assets"
    TMP_FOLDER = "tmp"
    PRIVATE_PREFIX = "_"

    def initialize(project, dir:)
      @project = project
      @dir = dir
    end

    def src? = File.directory?(absolute(SRC_FOLDER)) && !::Boto::Templates.frontend?(@project.template)

    # The folder whose tree is the project's namespace root.
    def source_root = src? ? absolute(SRC_FOLDER) : @dir

    def folder(kind)
      @project.paths.fetch(kind) { default_folder(kind) }
    end

    # The folder as the test tree names it: test/ mirrors src/ without repeating its name.
    def test_folder(kind)
      src? ? folder(kind).delete_prefix(SRC_PREFIX) : folder(kind)
    end

    def roots
      (CODE_KINDS.map { |kind| absolute(folder(kind)) } + [components_root]).select { |path| File.directory?(path) }
    end

    def middlewares_root = absolute(folder(:middlewares))

    def views_root = absolute(folder(VIEWS_KIND))

    # Components are a root of their own: their namespace is not the views' one.
    def components_root = File.join(views_root, COMPONENTS_FOLDER)

    # The views' layouts (_layouts/<name>.html.erb): a private folder, so no Ruby is loaded from it.
    def layouts_root = File.join(views_root, LAYOUTS_FOLDER)

    # The project's CSS and hook scripts: under src/ when the project has one.
    def assets_root = File.join(source_root, ASSETS_FOLDER)

    # Files the build generates (the views' stylesheet); tmp is a reserved folder, never loaded as code.
    def tmp_root = absolute(TMP_FOLDER)

    # Migrations define no constant, so a declared migrations folder outside db/ must not be loaded as code.
    def ignored
      reserved_paths + ignore_paths + root_ruby_files + [absolute(folder(MIGRATIONS_KIND))] + private_view_dirs
    end

    # Ruby files in views/ private folders (_layouts...): not loaded, so a class there would do nothing.
    def misplaced_view_files
      private_view_dirs.flat_map { |dir| Dir.glob(RUBY_TREE, base: dir).map { project_relative(File.join(dir, _1)) } }.sort
    end

    # Top-level folders of the source root, loaded as namespaces or as the parent of a root.
    # Relative to the project, so `src/utils` in the src layout.
    def source_dirs
      excluded = ignored
      source_children
        .reject { |path| excluded.include?(path) || File.basename(path).start_with?(HIDDEN_PREFIX) }
        .map { project_relative(_1) }
        .sort
    end

    # Code folders at the project top that hold Ruby files: the src layout must not coexist with them.
    def mixed_folders
      return [] unless src?

      CODE_FOLDERS.select { |name| File.directory?(absolute(name)) && ruby_files?(name) }.sort
    end

    # True when the folder (relative to the project) holds Ruby files at any depth.
    def ruby_files?(folder)
      !Dir.glob(RUBY_TREE, base: absolute(folder)).empty?
    end

    private

    def default_folder(kind)
      default = ::Boto::Project::DEFAULT_PATHS.fetch(kind)
      src? && kind != MIGRATIONS_KIND ? "#{SRC_PREFIX}#{default}" : default
    end

    def absolute(relative)
      File.join(@dir, relative)
    end

    def project_relative(path)
      path.delete_prefix(File.join(@dir, ""))
    end

    def reserved_paths
      ::Boto::Project::RESERVED_DIRS.map { |name| absolute(name) }
    end

    # Zeitwerk would name these after the constant they would define (_layouts -> Views::Layouts), so they are left out.
    def private_view_dirs
      Dir.glob("#{PRIVATE_PREFIX}*", base: views_root)
         .reject { _1 == COMPONENTS_FOLDER }
         .map { File.join(views_root, _1) }
         .select { File.directory?(_1) }
    end

    def ignore_paths
      @project.paths.fetch(IGNORE_OPTION, []).map { |folder| absolute(folder) }
    end

    def root_ruby_files
      [@dir, source_root].uniq.flat_map { |root| Dir.glob(RUBY_FILES, base: root).map { File.join(root, _1) } }
    end

    def source_children
      return [] unless File.directory?(source_root)

      Dir.children(source_root).map { File.join(source_root, _1) }.select { File.directory?(_1) }
    end
  end
end
