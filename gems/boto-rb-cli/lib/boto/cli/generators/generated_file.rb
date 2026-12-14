# frozen_string_literal: true

require "fileutils"

module Boto
  module CLI
    module Generators
      # A file to write, with its path relative to the project folder. An update rewrites a file the project already
      # has (a config's Boto.configure, a Gemfile) with its new content; only a create refuses an existing file.
      class GeneratedFile < Data.define(:path, :content, :update)
        def initialize(path:, content:, update: false) = super

        def action = update ? "update" : "create"

        # Every write stays inside the project folder, even if a name ever slips past ConstantName.
        def target(dir)
          root = File.expand_path(dir)
          absolute = File.expand_path(path, root)
          return absolute if absolute.start_with?("#{root}#{File::SEPARATOR}")

          raise Error, %(path "#{path}" leaves the project folder)
        end

        def exist?(dir) = File.exist?(target(dir))

        def write(dir)
          absolute = target(dir)
          FileUtils.mkdir_p(File.dirname(absolute))
          File.write(absolute, content)
        end
      end
    end
  end
end
