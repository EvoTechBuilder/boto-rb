# frozen_string_literal: true

require "erb"
require "uri"

module Boto
  module Database
    # Builds the one url that boto-rb-orm reads from a database.yml block: its url, its separate fields, or both.
    # The fields win over the url. pool_timeout is not part of the url.
    class OrmUrl
      POSTGRES_ADAPTERS = %w[postgres postgresql].freeze
      POSTGRES_SCHEME = "postgres"
      SQLITE_ADAPTER = "sqlite"
      # The fields libpq reads from the url query, under the names libpq uses.
      QUERY_FIELDS = {
        sslmode: "sslmode", sslrootcert: "sslrootcert", connect_timeout: "connect_timeout",
        application_name: "application_name", encoding: "client_encoding"
      }.freeze
      SEARCH_PATH_KEY = :search_path
      DRIVER_OPTIONS_KEY = :driver_options

      def self.build(url, options)
        return sqlite(url, options) if sqlite?(url, options)
        return postgres(url, options) if postgres?(url, options)

        url
      end

      def self.sqlite?(url, options)
        options[:adapter] == SQLITE_ADAPTER || (options[:adapter].nil? && url.to_s.start_with?("sqlite:"))
      end

      def self.postgres?(url, options)
        POSTGRES_ADAPTERS.include?(options[:adapter]) || (options[:adapter].nil? && url.to_s.start_with?("postgres"))
      end

      def self.sqlite(url, options)
        return url unless options.key?(:database)

        SqliteUrl.from_path(options[:database])
      end

      def self.postgres(url, options)
        uri = url && URI.parse(url)
        URI::Generic.build(**postgres_parts(uri, options)).to_s
      end

      def self.postgres_parts(uri, options)
        { scheme: POSTGRES_SCHEME, userinfo: userinfo(uri, options), host: options.fetch(:host, uri&.host),
          port: options.fetch(:port, uri&.port), path: path(uri, options), query: query(uri, options) }
      end

      def self.userinfo(uri, options)
        user = options.fetch(:username, uri&.user)
        return unless user

        password = options.fetch(:password, uri&.password && URI::RFC2396_PARSER.unescape(uri.password))
        [ERB::Util.url_encode(user), password && ERB::Util.url_encode(password.to_s)].compact.join(":")
      end

      def self.path(uri, options)
        database = options.fetch(:database, uri&.path&.delete_prefix("/"))
        database && "/#{database}"
      end

      def self.query(uri, options)
        params = uri ? URI.decode_www_form(uri.query.to_s).to_h : {}
        params.merge!(query_fields(options), driver_options(options))
        params.empty? ? nil : URI.encode_www_form(params)
      end

      def self.query_fields(options)
        fields = options.slice(*QUERY_FIELDS.keys).to_h { |key, value| [QUERY_FIELDS.fetch(key), value.to_s] }
        return fields unless options.key?(SEARCH_PATH_KEY)

        fields.merge("options" => "-csearch_path=#{Array(options[SEARCH_PATH_KEY]).join(',')}")
      end

      def self.driver_options(options)
        options.fetch(DRIVER_OPTIONS_KEY, {}).to_h { |key, value| [key.to_s, value.to_s] }
      end

      private_class_method :sqlite?, :postgres?, :sqlite, :postgres, :postgres_parts, :userinfo, :path, :query,
                           :query_fields, :driver_options
    end
  end
end
