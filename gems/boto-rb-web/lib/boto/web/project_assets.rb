# frozen_string_literal: true

require "digest"

module Boto
  module Web
    # The images and fonts of a project (src/assets/), served under /boto-web/assets/<name>. Only files whose name is
    # lowercase letters, digits, "_" and "-" plus a known extension are loaded, so nothing outside the folder is read.
    class ProjectAssets
      class TooLargeError < StandardError
      end

      PATTERN = /\A[a-z0-9_-]+\.(svg|png|jpg|jpeg|gif|webp|avif|ico|woff2)\z/
      CONTENT_TYPES = {
        "svg" => "image/svg+xml",
        "png" => "image/png",
        "jpg" => "image/jpeg",
        "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "avif" => "image/avif",
        "ico" => "image/x-icon",
        "woff2" => "font/woff2"
      }.freeze
      MAX_SIZE = 2 * 1024 * 1024
      DIGEST_SIZE = 16
      IMMUTABLE = "public, max-age=31536000, immutable"
      REVALIDATE = "no-cache"
      SVG_CSP = "default-src 'none'; style-src 'unsafe-inline'; sandbox"
      NOT_FOUND = [404, { "content-type" => "text/plain" }, ["not found"]].freeze

      # One loaded file. versioned and unversioned are the response headers for a request with and without the
      # digest in the query; they are built once, when the file is read.
      Asset = Struct.new(:mtime, :digest, :query, :chunks, :versioned, :unversioned)

      # reload: check the folder and the mtimes on each call and path (development). Otherwise the files are read
      # once, at boot.
      def initialize(directory:, reload: false, mtime: File.method(:mtime))
        @directory = directory
        @reload = reload
        @mtime = mtime
        @assets = {}
        sync
      end

      def call(env)
        sync if @reload
        asset = @assets[env[Boto::App::PATH_PARAMS_KEY].fetch(:name)]
        return NOT_FOUND unless asset

        headers = env["QUERY_STRING"] == asset.query ? asset.versioned : asset.unversioned
        [200, headers, asset.chunks]
      end

      def path(name, script_name:)
        sync if @reload
        asset = @assets.fetch(name) { raise MissingAssetError, "no asset #{name} in #{@directory}" }
        "#{script_name}/boto-web/assets/#{name}?v=#{asset.digest}"
      end

      private

      # Drops the files that are gone, reads the new and the changed ones, keeps the rest.
      def sync
        names = file_names
        @assets.select! { |name, _| names.include?(name) }
        names.each { |name| @assets[name] = load(name) if stale?(name) }
      end

      def stale?(name)
        asset = @assets[name]
        asset.nil? || asset.mtime != @mtime.call(File.join(@directory, name))
      end

      # nil: a project without a layout (the tests of the runtime), which has no assets.
      def file_names
        return [] unless @directory && File.directory?(@directory)

        Dir.children(@directory).select { |name| PATTERN.match?(name) && File.file?(File.join(@directory, name)) }
      end

      def load(name)
        path = File.join(@directory, name)
        size = File.size(path)
        raise TooLargeError, "#{name} has #{size} bytes (limit #{MAX_SIZE})" if size > MAX_SIZE

        body = File.binread(path).freeze
        digest = Digest::SHA256.hexdigest(body)[0, DIGEST_SIZE]
        base = base_headers(name)
        Asset.new(@mtime.call(path), digest, "v=#{digest}", [body].freeze,
                  base.merge("cache-control" => IMMUTABLE).freeze,
                  base.merge("cache-control" => REVALIDATE).freeze)
      end

      def base_headers(name)
        extension = File.extname(name).delete_prefix(".")
        headers = { "content-type" => CONTENT_TYPES.fetch(extension), "x-content-type-options" => "nosniff" }
        headers["content-security-policy"] = SVG_CSP if extension == "svg"
        headers
      end
    end
  end
end
