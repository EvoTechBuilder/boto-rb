# frozen_string_literal: true

module Boto
  module Web
    # A file served as it is: the project's stylesheet, written by Stylesheet.build. Read at boot; with reload: (development)
    # read again on each request whose file has a newer mtime, so a rewritten file shows without a restart.
    class StaticFile
      def initialize(path:, content_type:, reload: false, mtime: File.method(:mtime))
        @path = path
        @content_type = content_type
        @reload = reload
        @mtime = mtime
        @stamp = mtime.call(path)
        @body = read
      end

      def call(_env)
        refresh if @reload
        [200, { "content-type" => @content_type }, [@body]]
      end

      private

      def refresh
        stamp = @mtime.call(@path)
        return if stamp == @stamp

        @stamp = stamp
        @body = read
      end

      def read = File.read(@path, encoding: Encoding::UTF_8).freeze
    end
  end
end
