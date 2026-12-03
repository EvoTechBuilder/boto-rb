# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # Summarizes which gems changed between two Gemfile.projects texts, one line per gem.
      class GemfileChanges
        GEM_LINE = /\Agem "([^"]+)"/
        ADDED = "+"
        REMOVED = "-"
        CHANGED = "~"

        def initialize(before, after)
          @before = gems_by_name(before)
          @after = gems_by_name(after)
        end

        def lines
          (@before.keys | @after.keys).sort.filter_map { change_line(_1) }
        end

        private

        def change_line(name)
          old_line = @before[name]
          new_line = @after[name]
          return "#{ADDED} #{name}" if old_line.nil?
          return "#{REMOVED} #{name}" if new_line.nil?
          return "#{CHANGED} #{name}" if old_line != new_line
        end

        def gems_by_name(text)
          text.to_s.each_line(chomp: true).each_with_object({}) do |line, gems|
            name = line[GEM_LINE, 1]
            gems[name] = line if name
          end
        end
      end
    end
  end
end
