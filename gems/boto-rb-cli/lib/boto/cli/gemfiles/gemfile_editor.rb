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
        def missing(declarations) = self.class.missing_in(read, declarations)

        def append(declarations)
          return if declarations.empty?

          File.write(@path, self.class.addition(read, declarations), mode: "a")
        end

        # The pure part, for callers that rewrite the content themselves.
        def self.missing_in(content, declarations)
          declarations.reject { |name, _line| content.match?(declaration_pattern(name)) }
        end

        # The text to append to content: the missing lines, each on its own line.
        def self.addition(content, declarations)
          return "" if declarations.empty?

          separator(content) + declarations.values.map { "#{it}\n" }.join
        end

        def self.declaration_pattern(name) = /^\s*gem\s+["']#{Regexp.escape(name)}["']/

        def self.separator(content) = content.empty? || content.end_with?("\n") ? "" : "\n"

        private_class_method :declaration_pattern, :separator

        private

        def read
          raise Error, "Gemfile not found in #{File.dirname(@path)}" unless File.file?(@path)

          File.read(@path, encoding: Encoding::UTF_8)
        end
      end
    end
  end
end
