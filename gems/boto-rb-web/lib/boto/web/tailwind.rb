# frozen_string_literal: true

require "open3"
require "tmpdir"

module Boto
  module Web
    # The Tailwind 4 binary of the project's tailwindcss-ruby gem, run on one file. The process goes through
    # runner:, so the tests run without the binary.
    class Tailwind
      class Error < StandardError
      end

      GEM_NAME = "tailwindcss-ruby"
      MINIFY_FLAG = "--minify"

      # Runs the command in chdir; returns its stderr and whether it succeeded.
      class ProcessRunner
        def call(args, chdir:)
          _stdout, stderr, status = Open3.capture3(*args, chdir:)
          [stderr, status.success?]
        end
      end

      # nil when the project does not bring tailwindcss-ruby: the CSS then goes without Tailwind.
      def self.for_project(spec: Gem::Specification, runner: ProcessRunner.new, executable: method(:gem_executable),
                           minify: false)
        return nil unless spec.find_all_by_name(GEM_NAME).any?

        new(executable: executable.call, runner:, minify:)
      rescue LoadError
        nil
      end

      def self.gem_executable
        require "tailwindcss/ruby"
        Tailwindcss::Ruby.executable
      end

      attr_reader :executable, :runner, :minify

      # minify: true in production, where the CSS ships as it is.
      def initialize(executable:, runner: ProcessRunner.new, minify: false)
        @executable = executable
        @runner = runner
        @minify = minify
      end

      # The compiled CSS of one file. The binary runs in the file's folder, so its relative imports resolve.
      def compile(input)
        Dir.mktmpdir do |dir|
          output = File.join(dir, "compiled.css")
          run(input, output)
          File.read(output, encoding: Encoding::UTF_8)
        end
      end

      private

      def run(input, output)
        stderr, success = runner.call(command(input, output), chdir: File.dirname(input))
        raise Error, "tailwind failed on #{input}: #{stderr}" unless success
      end

      def command(input, output)
        [executable, "-i", input, "-o", output, *(MINIFY_FLAG if minify)]
      end
    end
  end
end
