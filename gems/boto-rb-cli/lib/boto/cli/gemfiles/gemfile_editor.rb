# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # Adds gem lines to a solution's Gemfile. Like `boto templates install`, it only appends:
      # the Gemfile is the user's file, so nothing already written in it is rewritten.
      class GemfileEditor
        FILE_NAME = "Gemfile"

        def initialize(dir)
          @path = File.join(dir, FILE_NAME)
        end

        # Declarations map a gem name to its Gemfile line; returns the ones the Gemfile does not declare yet.
        def missing(declarations)
          content = read
          declarations.reject { |name, _line| content.match?(declaration_pattern(name)) }
        end

        def append(declarations)
          return if declarations.empty?

          content = read
          File.write(@path, separator(content) + declarations.values.map { "#{_1}\n" }.join, mode: "a")
        end

        private

        def read
          raise Error, "Gemfile not found in #{File.dirname(@path)}" unless File.file?(@path)

          File.read(@path, encoding: Encoding::UTF_8)
        end

        def declaration_pattern(name) = /^\s*gem\s+["']#{Regexp.escape(name)}["']/

        def separator(content) = content.empty? || content.end_with?("\n") ? "" : "\n"
      end
    end
  end
end
