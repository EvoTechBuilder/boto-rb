# frozen_string_literal: true

require "bundler"

module Boto
  module CLI
    module Gemfiles
      # Lists the gems declared in the solution's root Gemfile. Only evaluates it: no resolution, no network.
      class RootGemfile
        FILE_NAME = "Gemfile"

        # Skips Gemfile.projects, which the root Gemfile loads and which is generated from the projects.
        class Reader < Bundler::Dsl
          def eval_gemfile(path, contents = nil)
            return if File.basename(path) == ProjectsGemfile::FILE_NAME

            super
          end
        end

        def initialize(root)
          @root = root
          @path = File.join(root, FILE_NAME)
        end

        def gem_names
          raise Error, "Gemfile not found in #{@root}" unless File.file?(@path)

          evaluate.dependencies.map(&:name)
        end

        private

        def evaluate
          reader = Reader.new
          reader.eval_gemfile(@path)
          reader
        rescue Bundler::GemfileError => error
          raise Error, "Gemfile: #{error.message}"
        end
      end
    end
  end
end
