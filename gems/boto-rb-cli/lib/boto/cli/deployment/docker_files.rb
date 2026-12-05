# frozen_string_literal: true

require "fileutils"

module Boto
  module CLI
    module Deployment
      # What the webapi Dockerfile takes from the solution (its Ruby version and database packages),
      # and the .dockerignore at the solution root.
      class DockerFiles
        IGNORE_FILE = ".dockerignore"
        RUBY_VERSION_FILE = ".ruby-version"
        SOLUTION_TEMPLATE = "solution"

        def initialize(root:)
          @root = root
        end

        def locals(project, driver)
          { ruby_version: ruby_version, path: project.path,
            build_packages: DockerPackages.build(driver), runtime_packages: DockerPackages.runtime(driver) }
        end

        # Copies the solution's .dockerignore when the root has none; returns whether it did.
        def copy_ignore_file
          target = File.join(@root, IGNORE_FILE)
          return false if File.exist?(target)

          FileUtils.cp(File.join(Generators::Base.official_dir(SOLUTION_TEMPLATE), IGNORE_FILE), target)
          true
        end

        private

        def ruby_version
          path = File.join(@root, RUBY_VERSION_FILE)
          version = File.file?(path) ? File.read(path, encoding: Encoding::UTF_8).strip : ""
          version.empty? ? RUBY_VERSION : version
        end
      end
    end
  end
end
