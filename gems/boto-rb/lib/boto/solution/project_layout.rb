# frozen_string_literal: true

module Boto
  # Where a project's code lives: the default folders, or the ones its `paths:` declares.
  # A project with a src/ folder keeps its code there (layout src), except frontend templates,
  # whose src/ is TypeScript that the Ruby loader must not see.
  class ProjectLayout
    # Migrations are read by the database tools, and views/ holds only templates and styles: neither is code.
    CODE_KINDS = (::Boto::Project::DEFAULT_PATHS.keys - %i[migrations views]).freeze
    CODE_FOLDERS = ::Boto::Project::DEFAULT_PATHS.values_at(*CODE_KINDS).freeze
    MIGRATIONS_KIND = :migrations
    VIEWS_KIND = :views
    SRC_FOLDER = "src"
    SRC_PREFIX = "#{SRC_FOLDER}/"
    IGNORE_OPTION = :ignore
    RUBY_FILES = "*.rb"
    RUBY_TREE = "**/*.rb"
    RUBY_EXTENSION = ".rb"
    TEMPLATE_EXTENSION = ".html.erb"
    HIDDEN_PREFIX = "."
    COMPONENTS_FOLDER = "_components"
    COMPONENTS_PREFIX = "#{COMPONENTS_FOLDER}/"
    LAYOUTS_FOLDER = "_layouts"
    ASSETS_FOLDER = "assets"
    TMP_FOLDER = "tmp"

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
      CODE_KINDS.map { |kind| absolute(folder(kind)) }.select { |path| File.directory?(path) }
    end

    def middlewares_root = absolute(folder(:middlewares))

    def components_root = absolute(folder(:components))

    def views_root = absolute(folder(VIEWS_KIND))

    # The views' layouts (_layouts/<name>.html.erb), under views/ like every template.
    def layouts_root = File.join(views_root, LAYOUTS_FOLDER)

    # The project's CSS and hook scripts: under src/ when the project has one.
    def assets_root = File.join(source_root, ASSETS_FOLDER)

    # Files the build generates (the views' stylesheet); tmp is a reserved folder, never loaded as code.
    def tmp_root = absolute(TMP_FOLDER)

    # Migrations define no constant, so a declared migrations folder outside db/ must not be loaded as code.
    # views/ is never code: a Ruby file there must move (see misplaced_view_files).
    def ignored
      reserved_paths + ignore_paths + root_ruby_files + [absolute(folder(MIGRATIONS_KIND)), views_root]
    end

    # Ruby files in views/ (at any depth): not loaded, so each one must move to endpoints/ or components/.
    def misplaced_view_files
      Dir.glob(RUBY_TREE, base: views_root).map { project_relative(File.join(views_root, _1)) }.sort
    end

    # Where a misplaced view file goes: components under components/, anything else under endpoints/.
    def view_file_destination(view_file)
      inside = relative_under(views_root, absolute(view_file))
      if inside.start_with?(COMPONENTS_PREFIX)
        return File.join(folder(:components), inside.delete_prefix(COMPONENTS_PREFIX))
      end

      File.join(folder(:endpoints), inside)
    end

    # The template a page or component file renders: views/ mirrors endpoints/, and components/ go to _components/.
    def template_path_for(source_file)
      if (relative = relative_under(absolute(folder(:endpoints)), source_file))
        File.join(views_root, template_name(relative))
      elsif (relative = relative_under(components_root, source_file))
        File.join(views_root, COMPONENTS_FOLDER, template_name(relative))
      end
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

    # The path under root without its root, or nil when the path is not inside root.
    def relative_under(root, path)
      prefix = File.join(root, "")
      path.delete_prefix(prefix) if path.start_with?(prefix)
    end

    def template_name(relative)
      "#{relative.delete_suffix(RUBY_EXTENSION)}#{TEMPLATE_EXTENSION}"
    end

    def reserved_paths
      ::Boto::Project::RESERVED_DIRS.map { |name| absolute(name) }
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
