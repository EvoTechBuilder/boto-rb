# frozen_string_literal: true

module Boto
  # The view layer rule: a view or a component reads through its endpoint, so it must not reach the operations,
  # repositories or models of its project or its refs. Reads the files with Prism; nothing loads.
  class ViewLayer
    Violation = Data.define(:path, :line, :constant)
    # namespace: the project's namespace name; layer: its ViewLayer, which reads the project's folders.
    Owner = Data.define(:namespace, :layer)

    LAYER_KINDS = %i[operations repositories models].freeze
    VIEW_KINDS = %i[views components].freeze
    RUBY_TREE = "**/*.rb"
    RUBY_EXTENSION = ".rb"
    PATH_SEPARATOR = "/"
    NAMESPACE_SEPARATOR = "::"

    # The project first, then each of its refs: the names a view of the project must not reach. Reads no file.
    def self.owners(project, solution:, root:)
      [project, *project.refs.map { solution.project(it) }].map do |owner|
        dir = File.join(root, owner.path)
        Owner.new(namespace: owner.namespace_name, layer: new(ProjectLayout.new(owner, dir:), dir:))
      end
    end

    # layout: the project's Boto::ProjectLayout; dir: the project folder (violation paths are relative to it).
    def initialize(layout, dir:)
      @layout = layout
      @dir = dir
    end

    # Constants declared by the project's operation, repository and model files: operations/products/list.rb under
    # the namespace Sales is Sales::Products::List, as the loader names it.
    def layer_constants(namespace)
      LAYER_KINDS.flat_map do |kind|
        folder = @layout.folder(kind)
        project_ruby_files(folder).map { constant_of(namespace, folder, it) }
      end
    end

    # One violation per use, in the view and component files, of a forbidden constant or of one under it.
    def violations(forbidden)
      forbidden = forbidden.to_set
      roots = forbidden.map { it.split(NAMESPACE_SEPARATOR).first }.uniq
      VIEW_KINDS.flat_map do |kind|
        project_ruby_files(@layout.folder(kind)).flat_map { violations_in(it, forbidden, roots) }
      end
    end

    private

    # Relative to the project folder, sorted; a folder that does not exist has no files.
    def project_ruby_files(folder)
      Dir.glob(RUBY_TREE, base: File.join(@dir, folder)).sort.map { File.join(folder, it) }
    end

    def constant_of(namespace, folder, path)
      segments = path.delete_prefix(File.join(folder, "")).delete_suffix(RUBY_EXTENSION).split(PATH_SEPARATOR)
      [namespace, *segments.map { Project.namespace_for(it) }].join(NAMESPACE_SEPARATOR)
    end

    def violations_in(path, forbidden, roots)
      scan = Isolation::Scanner.scan(File.read(File.join(@dir, path), encoding: Encoding::UTF_8), path: path)
      scan.used.filter_map do |use|
        Violation.new(path: path, line: use.line, constant: use.constant) if forbidden_use?(use.constant, forbidden,
                                                                                            roots)
      end
    rescue Isolation::Scanner::SyntaxError
      [] # the boot reports a file that does not parse
    end

    # The scan has the name as written: inside module Shop, Orders::Change is Shop::Orders::Change, so a relative name
    # is also tried under each project namespace, as Ruby resolves it.
    def forbidden_use?(constant, forbidden, roots)
      forbidden?(constant, forbidden) || roots.any? { forbidden?("#{it}#{NAMESPACE_SEPARATOR}#{constant}", forbidden) }
    end

    # A use is forbidden when it is a forbidden name or a constant under one (Sales::Products::List::Result).
    def forbidden?(constant, forbidden)
      segments = constant.split(NAMESPACE_SEPARATOR)
      (1..segments.size).any? { forbidden.include?(segments.first(it).join(NAMESPACE_SEPARATOR)) }
    end
  end
end
