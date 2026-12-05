# frozen_string_literal: true

require "bundler"

module Boto
  module CLI
    module Gemfiles
      # Drivers that block the reactor of the process (every request waits for them) and the non-blocking gem to use
      # instead. Only warns: `boto check` reports them without failing.
      class BlockingGems
        LOCKFILE = "Gemfile.lock"
        BLOCKING_GEMS = { "mysql2" => "trilogy" }.freeze
        MESSAGE = "warning: %<gem>s blocks the reactor (every request of the process waits); use %<alternative>s instead"

        def initialize(root:)
          @root = root
        end

        def warnings
          names = locked_names
          BLOCKING_GEMS.filter_map do |gem, alternative|
            format(MESSAGE, gem: gem, alternative: alternative) if names.include?(gem)
          end
        end

        private

        def locked_names
          path = File.join(@root, LOCKFILE)
          return [] unless File.file?(path)

          Bundler::LockfileParser.new(File.read(path, encoding: Encoding::UTF_8)).specs.map(&:name)
        end
      end
    end
  end
end
