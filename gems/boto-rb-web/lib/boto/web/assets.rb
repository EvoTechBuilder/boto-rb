# frozen_string_literal: true

module Boto
  module Web
    # The browser runtime (assets/boto-web/) and the module of each component, served under /boto-web/. The runtime's
    # .js files go out without the lines that are only a comment: the same rule scripts/size.js measures.
    class Assets
      DIRECTORY = File.expand_path("../../../assets/boto-web", __dir__)
      FILE_PATTERN = %r{\A([a-z0-9_-]+)\.(js|css)\z}
      COMPONENT_PATTERN = /\A([A-Za-z0-9_-]+)\.js\z/
      COMMENT_LINE = %r{\A\s*//}
      CONTENT_TYPES = { "js" => "text/javascript; charset=utf-8", "css" => "text/css; charset=utf-8" }.freeze
      MODULE_TYPE = CONTENT_TYPES["js"]
      NOT_FOUND = [404, { "content-type" => "text/plain" }, ["not found"]].freeze
      URL_SEPARATOR = "--"
      CLASS_SEPARATOR = "::"

      def initialize(modules:, directory: DIRECTORY)
        @modules = modules
        @directory = directory
        @served = {}
      end

      # GET /boto-web/:file. The pattern refuses any path part, so ".." and encoded separators never reach the disk.
      def file(env)
        match = FILE_PATTERN.match(path_param(env, :file))
        return NOT_FOUND unless match && File.file?(File.join(@directory, match[0]))

        [200, { "content-type" => CONTENT_TYPES.fetch(match[2]) }, [@served[match[0]] ||= read(match[0], match[2])]]
      end

      # GET /boto-web/components/:name. The URL name is the class name with "--" for "::"; the registry decides.
      def component(env)
        match = COMPONENT_PATTERN.match(path_param(env, :name))
        source = match && @modules.fetch(match[1].gsub(URL_SEPARATOR, CLASS_SEPARATOR))
        return NOT_FOUND unless source

        [200, { "content-type" => MODULE_TYPE }, [source]]
      end

      private

      def read(name, ext)
        text = File.read(File.join(@directory, name)).freeze
        ext == "js" ? without_comment_lines(text).freeze : text
      end

      def without_comment_lines(text)
        text.split("\n").reject { COMMENT_LINE.match?(_1) }.join("\n")
      end

      def path_param(env, key) = env[Boto::App::PATH_PARAMS_KEY].fetch(key)
    end
  end
end
