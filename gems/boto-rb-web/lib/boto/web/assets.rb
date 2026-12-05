# frozen_string_literal: true

module Boto
  module Web
    # The browser runtime (assets/boto-web/) and the module of each component, served under /boto-web/. The runtime's
    # .js files go out without the lines that are only a comment: the same rule scripts/size.js measures.
    class Assets
      DIRECTORY = File.expand_path("../../../assets/boto-web", __dir__)
      # Root files, one folder level under runtime, dom, net and template, and template/ruby. Dots only before the ext.
      FILE_PATTERN = %r{\A(?:(?:runtime|dom|net)/|template/(?:ruby/)?)?[a-z0-9_-]+\.(js|css)\z}
      FILE_PARAMS = %i[folder subfolder file].freeze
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

      # GET /boto-web/[:folder/[:subfolder/]]:file. The pattern accepts only the known folders: "..", encoded
      # separators never reach the disk.
      def file(env)
        match = FILE_PATTERN.match(env[Boto::App::PATH_PARAMS_KEY].values_at(*FILE_PARAMS).compact.join("/"))
        return NOT_FOUND unless match && File.file?(File.join(@directory, match[0]))

        [200, { "content-type" => CONTENT_TYPES.fetch(match[1]) }, [@served[match[0]] ||= read(match[0], match[1])]]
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
        # UTF-8 whatever the locale: under LANG=C the default external encoding is US-ASCII and the runtime has accents.
        text = File.read(File.join(@directory, name), encoding: Encoding::UTF_8).freeze
        ext == "js" ? without_comment_lines(text).freeze : text
      end

      def without_comment_lines(text)
        text.split("\n").reject { COMMENT_LINE.match?(_1) }.join("\n")
      end

      def path_param(env, key) = env[Boto::App::PATH_PARAMS_KEY].fetch(key)
    end
  end
end
