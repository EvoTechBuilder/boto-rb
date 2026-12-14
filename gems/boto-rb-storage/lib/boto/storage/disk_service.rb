# frozen_string_literal: true

require "fileutils"

module Boto
  module Storage
    # Keeps the bytes as files under a root folder. A write lands in a temporary
    # file first, so a failed copy never leaves a partial file under the final key.
    class DiskService < Service
      options required: %i[root]

      TEMP_SUFFIX = ".tmp"
      NOT_FOUND = "storage key not found: %s"
      OUTSIDE_ROOT = "storage key points outside the root: %s"

      attr_reader :root

      def self.build(name:, project_dir:, **options) = new(name:, project_dir:, **options)

      def initialize(name:, project_dir: Dir.pwd, **options)
        super(name: name, **options)
        @root = File.expand_path(options.fetch(:root), project_dir)
      end

      def write(key, io, content_type:, checksum:)
        path = path_for(key)
        FileUtils.mkdir_p(File.dirname(path))
        write_atomically(path, io)
      end

      def open(key)
        File.open(path_for(key), "rb")
      rescue Errno::ENOENT
        raise NotFound, format(NOT_FOUND, key)
      end

      def exist?(key)
        File.file?(path_for(key))
      end

      def delete(key)
        FileUtils.rm_f(path_for(key))
        true
      end

      # The root is created when missing, so a fresh project is healthy before its first upload.
      def healthy?
        FileUtils.mkdir_p(root)
        File.writable?(root)
      rescue SystemCallError
        false
      end

      private

      def write_atomically(path, io)
        temp = "#{path}#{TEMP_SUFFIX}"
        copy_to(temp, io)
        File.rename(temp, path)
      rescue StandardError, Interrupt
        FileUtils.rm_f(temp)
        raise
      end

      def copy_to(temp, io)
        io.rewind if io.respond_to?(:rewind)
        File.open(temp, "wb") { |file| IO.copy_stream(io, file) }
      end

      def path_for(key)
        path = File.expand_path(key, @root)
        return path if path.start_with?(@root + File::SEPARATOR)

        raise InvalidKey, format(OUTSIDE_ROOT, key)
      end
    end
  end
end
