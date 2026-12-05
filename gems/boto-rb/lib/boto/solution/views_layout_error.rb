# frozen_string_literal: true

module Boto
  class ViewsLayoutError < StandardError
    HEADER = %(project "%<name>s" has Ruby files in views/ folders that are not loaded (only _components/ is): %<files>s)
    FIX = "Fix: move them to views/_components/, or drop the leading underscore from the folder"
    FILE_SEPARATOR = ", "
    SEPARATOR = "\n"

    attr_reader :projects

    # entries: project => the Ruby files it keeps in private views/ folders
    def initialize(entries)
      @projects = entries.keys.map(&:name).freeze
      super(entries.map { |project, files| project_block(project, files) }.join(SEPARATOR))
    end

    private

    def project_block(project, files)
      [format(HEADER, name: project.name, files: files.join(FILE_SEPARATOR)), FIX].join(SEPARATOR)
    end
  end
end
