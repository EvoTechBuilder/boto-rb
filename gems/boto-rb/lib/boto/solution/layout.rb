# frozen_string_literal: true

module Boto
  # Refuses solutions whose HTTP projects still live in the legacy services/ folder,
  # or whose src/ layout has code folders outside it.
  class Layout
    def self.check!(solution, root:)
      legacy = solution.projects.select { legacy?(_1, root) }
      raise LegacyLayoutError.new(legacy) unless legacy.empty?

      mixed = solution.projects.filter_map { mixed_entry(_1, root) }.to_h
      raise MixedLayoutError.new(mixed) unless mixed.empty?

      misplaced = solution.projects.filter_map { misplaced_entry(_1, root) }.to_h
      raise ViewsLayoutError.new(misplaced) unless misplaced.empty?
    end

    def self.legacy?(project, root)
      return false unless project.legacy_path

      File.directory?(File.join(root, project.legacy_path)) &&
        !File.directory?(File.join(root, project.path))
    end
    private_class_method :legacy?

    def self.mixed_entry(project, root)
      folders = ProjectLayout.new(project, dir: File.join(root, project.path)).mixed_folders
      [project, folders] unless folders.empty?
    end
    private_class_method :mixed_entry

    def self.misplaced_entry(project, root)
      layout = ProjectLayout.new(project, dir: File.join(root, project.path))
      moves = layout.misplaced_view_files.map { [_1, layout.view_file_destination(_1)] }
      [project, moves] unless moves.empty?
    end
    private_class_method :misplaced_entry
  end
end
