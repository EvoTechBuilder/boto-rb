# frozen_string_literal: true

module Boto
  module Web
    # A file read once, at boot, and served as it is: the project's stylesheet, written by Stylesheet.build.
    class StaticFile
      def initialize(path:, content_type:)
        @body = File.read(path, encoding: Encoding::UTF_8).freeze
        @content_type = content_type
      end

      def call(_env) = [200, { "content-type" => @content_type }, [@body]]
    end
  end
end
