# frozen_string_literal: true

module Boto
  module Web
    # The hook scripts of a project (src/assets/hooks/<name>.js), served under /boto-web/hooks/. The name allows only
    # lowercase letters, digits, "_" and "-" before ".js": no dots or slashes, so nothing outside the folder is read.
    class Hooks
      PATTERN = /\A([a-z0-9_-]+)\.js\z/
      CONTENT_TYPE = "text/javascript; charset=utf-8"
      NOT_FOUND = [404, { "content-type" => "text/plain" }, ["not found"]].freeze

      # reload: read the file on each request (development, so an edit shows on reload). Otherwise each hook is read
      # once, at its first request, and kept (production).
      def initialize(directory:, reload: false)
        @directory = directory
        @reload = reload
        @served = {}
      end

      def call(env)
        match = PATTERN.match(env[Boto::App::PATH_PARAMS_KEY].fetch(:name))
        path = match && File.join(@directory, match[0])
        return NOT_FOUND unless path && File.file?(path)

        [200, { "content-type" => CONTENT_TYPE }, [source(match[1], path)]]
      end

      private

      def source(name, path)
        return read(path) if @reload

        @served[name] ||= read(path).freeze
      end

      def read(path) = File.read(path, encoding: Encoding::UTF_8)
    end
  end
end
