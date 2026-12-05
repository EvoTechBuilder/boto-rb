# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: with Tailwind, the CSS only has the classes written out in the templates, so a class
      # built with an ERB output (class="bg-<%= color %>-500") is lost. Only warns; the check still passes.
      class TailwindInterpolation
        GEM = "tailwindcss-ruby"
        # A class attribute whose value holds an ERB output, on the same line (a multi-line value is not seen).
        INTERPOLATED_CLASS = /class=(["'])(?:(?!\1).)*?<%=/
        MESSAGE = "%<project>s: %<file>s:%<line>d builds a class with an ERB output; Tailwind only generates the " \
                  "classes written out in full, so write each class out or choose it with a case"

        def initialize(project:, source:, gemfile:)
          @project = project
          @source = source
          @gemfile = gemfile
        end

        def warnings
          return [] unless tailwind?

          @source.templates.flat_map { warnings_for(_1) }
        end

        private

        def tailwind? = File.file?(@gemfile) && File.read(@gemfile, encoding: Encoding::UTF_8).include?(GEM)

        def warnings_for(relative)
          @source.read(relative).each_line.with_index(1).filter_map do |line, number|
            next unless INTERPOLATED_CLASS.match?(line)

            format(MESSAGE, project: @project, file: relative, line: number)
          end
        end
      end
    end
  end
end
