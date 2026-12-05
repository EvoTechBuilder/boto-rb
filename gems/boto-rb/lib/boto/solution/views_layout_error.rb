# frozen_string_literal: true

module Boto
  class ViewsLayoutError < StandardError
    HEADER = %(project "%<name>s": views/ holds only templates (.html.erb and .css); move the Ruby files:)
    MOVE = "  git mv %<from>s %<to>s"
    SEPARATOR = "\n"

    attr_reader :projects

    # entries: project => [[file, destination], ...], relative to the project; the git mv lines start at the solution root
    def initialize(entries)
      @projects = entries.keys.map(&:name).freeze
      super(entries.map { |project, moves| project_block(project, moves) }.join(SEPARATOR))
    end

    private

    def project_block(project, moves)
      lines = moves.map { |from, to| format(MOVE, from: File.join(project.path, from), to: File.join(project.path, to)) }
      [format(HEADER, name: project.name), *lines].join(SEPARATOR)
    end
  end
end
