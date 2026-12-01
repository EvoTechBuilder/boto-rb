# frozen_string_literal: true

module Boto
  module Plugins
    # Serves Swagger UI at a path, pointed at the document of the :openapi plugin. Assets are read at boot and
    # pages are built once per mount prefix, so a request is a table lookup that never touches disk or builds a route.
    class SwaggerUi < Boto::Plugin
      scope :global

      GET = "GET"
      HEAD = "HEAD"
      SERVED_METHODS = [GET, HEAD].freeze
      OK = 200
      PATH_PREFIX = "/"
      DEFAULT_PATH = "/docs"
      ASSETS_SEGMENT = "/assets/"
      OPENAPI_PLUGIN = :openapi
      BASIC_CHALLENGE = "Basic"
      HTML_TYPE = "text/html; charset=utf-8"
      JS_TYPE = "text/javascript; charset=utf-8"
      CONTENT_TYPE = "content-type"
      CACHE_CONTROL = "cache-control"
      # The page and initializer embed the document path, which can change without a new asset version.
      NO_CACHE = "no-cache"
      # Asset URLs carry the vendored version, so a new Swagger UI gets new URLs.
      IMMUTABLE = "public, max-age=31536000, immutable"
      DEPRECATED_LABEL = "(deprecated)"

      # Where the page is served (default /docs), for links such as the gateway panel's.
      attr_reader :path

      def attach(app)
        @openapi = find_openapi!(app)
        @documents = @openapi.documents
        @guard = @openapi.guard
        check_guard!
        check_no_endpoint_on_path!(app)
        @assets = Boto::SwaggerUi::Assets.load
        @table = build_table
        # Few prefixes exist (one per gateway), so one cached table per prefix stays small.
        @tables_by_prefix = {}
      end

      def call(env, app)
        return app.call(env) unless serves?(env)
        return answer(env) if @table.key?(env["PATH_INFO"])
        return Boto::Error::NotFound.new.to_response if env["PATH_INFO"].start_with?(@assets_prefix)

        app.call(env)
      end

      private

      def configure(path: DEFAULT_PATH)
        @path = validate_path(path)
        @assets_prefix = "#{@path}#{ASSETS_SEGMENT}"
        @responder = method(:respond)
      end

      def validate_path(path)
        return path if path.is_a?(String) && path.start_with?(PATH_PREFIX) && !path.end_with?(PATH_PREFIX)

        raise ArgumentError, "swagger_ui: path must be a String starting with \"/\" and not ending with \"/\", " \
                             "got #{path.inspect}"
      end

      def serves?(env)
        env["PATH_INFO"].start_with?(@path) && SERVED_METHODS.include?(env["REQUEST_METHOD"])
      end

      def answer(env)
        @guard ? @guard.call(env, @responder) : @responder.call(env)
      end

      def respond(env)
        content_type, body, cache_control = table_for(env).fetch(env["PATH_INFO"])
        [OK, { CONTENT_TYPE => content_type, CACHE_CONTROL => cache_control }, [body]]
      end

      # Keys are always PATH_INFO-based, so every table has the same keys; only the URLs in the page change.
      def table_for(env)
        prefix = env["SCRIPT_NAME"].to_s
        return @table if prefix.empty?

        @tables_by_prefix[prefix] ||= build_table(prefix)
      end

      def find_openapi!(app)
        openapi = app.plugins.find { |plugin| plugin.class.plugin_name == OPENAPI_PLUGIN }
        return openapi if openapi

        raise ArgumentError, "swagger_ui: needs plugin.use :openapi, because the page loads the document it names"
      end

      def check_guard!
        return if @guard.nil? || @guard.strategy.challenge.to_s.start_with?(BASIC_CHALLENGE)

        raise ArgumentError, "swagger_ui: a browser cannot send #{@guard.strategy.challenge.inspect} credentials, " \
                             "so the page could not load the document; " \
                             "use plugin.use :openapi, auth: false or plugin.use :auth, strategy: :basic"
      end

      def check_no_endpoint_on_path!(app)
        conflict = app.endpoints.find { |endpoint| endpoint.route == [GET, @path] }
        return if conflict.nil?

        raise ArgumentError, "swagger_ui: #{conflict.name} uses GET #{@path}, which the plugin already serves"
      end

      # The prefix only changes the URLs embedded in the page; the table keys and asset bodies stay the same.
      def build_table(prefix = "")
        base = asset_base
        page = Boto::SwaggerUi::Page.new(title: @openapi.title, document_url: "#{prefix}#{@openapi.path}",
                                         assets_path: "#{prefix}#{base}", versions: picker_versions(prefix))
        table = { @path => [HTML_TYPE, page.html, NO_CACHE] }
        table["#{base}/#{Boto::SwaggerUi::Page::INITIALIZER_NAME}"] = [JS_TYPE, page.initializer_js, NO_CACHE]
        Boto::SwaggerUi::Assets::FILES.each_key { |name| table["#{base}/#{name}"] = [*@assets.fetch(name), IMMUTABLE] }
        table.transform_values(&:freeze).freeze
      end

      # The gem version is in the URL too: boto.css and ruby.svg change with the gem, not with Swagger UI.
      def asset_base
        "#{@path}#{ASSETS_SEGMENT}#{@assets.version}-#{Boto::SwaggerUi::VERSION}"
      end

      # Empty without versions: the page then points at the complete document alone.
      def picker_versions(prefix)
        @documents.filter_map do |document|
          next if document[:name].nil?

          Boto::SwaggerUi::Page::Version.new(name: version_label(document), url: "#{prefix}#{document[:path]}")
        end
      end

      def version_label(document)
        document[:deprecated] ? "#{document[:name]} #{DEPRECATED_LABEL}" : document[:name]
      end
    end
  end
end
