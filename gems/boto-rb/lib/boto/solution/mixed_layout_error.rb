# frozen_string_literal: true

module Boto
  class MixedLayoutError < StandardError
    HEADER = %(project "%<name>s" has src/ and code outside it (%<folders>s): move these folders into %<path>s/src/)
    FOLDER_SEPARATOR = ", "
    SEPARATOR = "\n"

    attr_reader :projects

    # entries: project => the code folders it keeps outside src/
    def initialize(entries)
      @projects = entries.keys.map(&:name).freeze
      super(build_message(entries))
    end

    private

    def build_message(entries)
      entries.map { |project, folders| project_block(project, folders) }.join(SEPARATOR)
    end

    def project_block(project, folders)
      format(HEADER, name: project.name, folders: folders.join(FOLDER_SEPARATOR), path: project.path)
    end
  end
end
