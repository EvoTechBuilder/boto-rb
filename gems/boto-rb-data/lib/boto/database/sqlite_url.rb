# frozen_string_literal: true

require "fileutils"

module Boto
  module Database
    # A relative sqlite url names a file in the project folder, not in the folder the process was started from.
    module SqliteUrl
      SCHEME = "sqlite://"
      MEMORY_URL = "sqlite::memory:"
      MEMORY_PATH = ":memory:"
      ABSOLUTE_PREFIX = "/"

      def self.anchor(url, project_dir)
        return url if project_dir.nil? || !sqlite?(url) || absolute?(path_of(url))

        "#{SCHEME}#{File.join(project_dir.to_s, path_of(url))}"
      end

      # The url boto-rb-orm reads for a file path; the memory form keeps the pool at one connection.
      def self.from_path(path) = path == MEMORY_PATH ? MEMORY_URL : "#{SCHEME}#{path}"

      # Creates the folder of a file database, so the first connection does not fail on a fresh checkout.
      def self.prepare(target)
        return unless sqlite?(target)

        FileUtils.mkdir_p(File.dirname(path_of(target)))
      rescue SystemCallError
        # Left to the driver: it reports the unusable file with its own error, which the plugin wraps.
        nil
      end

      def self.sqlite?(target) = target.is_a?(String) && target.start_with?(SCHEME)

      def self.path_of(url) = url.delete_prefix(SCHEME)

      def self.absolute?(path) = path.start_with?(ABSOLUTE_PREFIX)
      private_class_method :sqlite?, :path_of, :absolute?
    end
  end
end
