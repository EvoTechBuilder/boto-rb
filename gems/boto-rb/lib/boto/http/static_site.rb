# frozen_string_literal: true

require "rack"
require "rack/files"

module Boto
  # Rack app for the dist/ of a frontend build: static files, SPA fallback and cache headers.
  class StaticSite
    ASSET_PREFIX = "/assets/"
    INDEX_PATH = "/index.html"
    INDEX_FILE = "index.html"
    HEAD_CLOSE = "</head>"
    TELEMETRY_META = "boto-telemetry"
    SOURCE_MAP_EXTENSION = ".map"
    READ_METHODS = %w[GET HEAD].freeze
    UNSAFE_CHARS = /[\\\0]/

    ASSET_CACHE = { "cache-control" => "public, max-age=31536000, immutable" }.freeze
    NO_CACHE = { "cache-control" => "no-cache" }.freeze
    NO_EXTRA_HEADERS = {}.freeze
    HTML_HEADERS = { "content-type" => "text/html; charset=utf-8" }.freeze
    NO_BODY = [].freeze

    NOT_FOUND_HEADERS = { "content-type" => "text/plain", "content-length" => "9" }.freeze
    NOT_FOUND_BODY = ["Not Found"].freeze
    METHOD_NOT_ALLOWED_HEADERS = { "allow" => "GET, HEAD", "content-length" => "0" }.freeze

    def initialize(dist_dir, base: "/", meta: nil)
      @dist_dir = File.expand_path(dist_dir)
      @base = base.delete_suffix("/")
      @base_prefix = "#{@base}/"
      @files = Rack::Files.new(@dist_dir)
      @index = inject_meta(read_index, meta).freeze
      @index_headers = HTML_HEADERS.merge(NO_CACHE, "content-length" => @index.bytesize.to_s).freeze
      @index_body = [@index].freeze
    end

    def call(env)
      return method_not_allowed unless READ_METHODS.include?(env["REQUEST_METHOD"])

      raw = relative_path(env["PATH_INFO"].to_s)
      return not_found unless raw

      path = Rack::Utils.unescape_path(raw)
      return not_found unless safe_path?(path) && !source_map?(path)
      return serve_file(env, raw, path) if File.file?(File.join(@dist_dir, path))
      return serve_index(env) if File.extname(path).empty?

      not_found
    end

    private

    def read_index
      unless Dir.exist?(@dist_dir)
        raise Boto::App::BootError,
              "static site: dist directory not found: #{@dist_dir} (run the Vite build first)"
      end

      index = File.join(@dist_dir, INDEX_FILE)
      unless File.file?(index)
        raise Boto::App::BootError,
              "static site: #{INDEX_FILE} not found in #{@dist_dir} (run the Vite build first)"
      end

      File.binread(index).freeze
    end

    # The meta goes in once, before </head>; a document without one gets it at the top.
    def inject_meta(html, meta)
      return html if meta.nil?

      tag = meta_tag(meta)
      return tag + html unless html.include?(HEAD_CLOSE)

      html.sub(HEAD_CLOSE) { "#{tag}#{HEAD_CLOSE}" }
    end

    # Binary, like the document it goes into, so a non-ASCII content cannot clash with its encoding.
    def meta_tag(content)
      %(<meta name="#{TELEMETRY_META}" content="#{Rack::Utils.escape_html(content)}">).b
    end

    # Returns the path below `base`, or nil when the request is outside it.
    def relative_path(raw)
      return raw if @base.empty?
      return "/" if raw == @base

      raw.delete_prefix(@base) if raw.start_with?(@base_prefix)
    end

    # Any segment starting with "." (dotfiles, "." and "..") is refused, which also stops traversal.
    def safe_path?(path)
      !UNSAFE_CHARS.match?(path) && path.split("/").none? { |segment| segment.start_with?(".") }
    end

    # Case-insensitive because macOS file systems serve "app.js.MAP" as "app.js.map".
    def source_map?(path)
      path.downcase.end_with?(SOURCE_MAP_EXTENSION)
    end

    def serve_file(env, raw, path)
      status, headers, body = @files.call(request_env(env, raw))
      headers.merge!(cache_headers(path)) if status == 200
      [status, headers, body]
    end

    def serve_index(env)
      return [200, @index_headers.dup, NO_BODY] if env["REQUEST_METHOD"] == "HEAD"

      [200, @index_headers.dup, @index_body]
    end

    # Rack 3 requires mutable response headers, so the frozen templates are copied per response.
    def not_found = [404, NOT_FOUND_HEADERS.dup, NOT_FOUND_BODY]

    def method_not_allowed = [405, METHOD_NOT_ALLOWED_HEADERS.dup, NO_BODY]

    def request_env(env, raw)
      return env if env["PATH_INFO"] == raw

      env.merge("PATH_INFO" => raw)
    end

    def cache_headers(path)
      return NO_CACHE if path == INDEX_PATH
      return ASSET_CACHE if path.start_with?(ASSET_PREFIX)

      NO_EXTRA_HEADERS
    end
  end
end
