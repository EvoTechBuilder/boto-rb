# frozen_string_literal: true

module Boto
  module Orm
    # Turns a database URL into the adapter, dialect and settings a Pool needs. Never echoes the URL in an error.
    class Url
      # memory: true only for SQLite in memory, where the pool must hold a single connection.
      Target = Data.define(:adapter_class, :dialect, :settings, :memory, :url)

      SCHEME_PATTERN = /\A([a-z][a-z0-9+.-]*):/i
      SQLITE_SCHEME = "sqlite"
      POSTGRES_SCHEMES = %w[postgres postgresql].freeze
      MYSQL_SCHEMES = %w[mysql mysql2 trilogy].freeze
      MEMORY_PATHS = [":memory:", ":memory"].freeze
      MEMORY_DATABASE = ":memory:"
      MYSQL_MESSAGE = "MySQL is not supported by Boto::Orm: use SQLite or PostgreSQL"
      USERINFO_PASSWORD = %r{(\A[a-z][a-z0-9+.-]*://[^:/@]*:)[^/]*@}i
      QUERY_PASSWORD = /([?&]password=)[^&]*/i
      MASKED = "***"

      def self.parse(url)
        scheme = scheme_of(url)
        case scheme
        when SQLITE_SCHEME then sqlite(url)
        when *POSTGRES_SCHEMES then postgres(url)
        when *MYSQL_SCHEMES then raise ArgumentError, MYSQL_MESSAGE
        else raise ArgumentError, "unsupported database URL scheme #{scheme.inspect}, use sqlite or postgres"
        end
      end

      # Only the password is hidden: the rest of the URL helps to tell the database apart in logs.
      def self.masked(url)
        url.sub(USERINFO_PASSWORD, "\\1#{MASKED}@").gsub(QUERY_PASSWORD, "\\1#{MASKED}")
      end

      def self.scheme_of(url)
        match = SCHEME_PATTERN.match(url.to_s)
        match ? match[1].downcase : ""
      end

      # sqlite:path, sqlite://path, sqlite:///absolute/path and the :memory: forms.
      def self.sqlite(url)
        _scheme, rest = url.split(":", 2)
        memory = MEMORY_PATHS.include?(rest)
        path = memory ? MEMORY_DATABASE : rest.delete_prefix("//")
        raise ArgumentError, "SQLite URL has no database path" if path.empty?

        Target.new(adapter_class: Adapters::Sqlite, dialect: Dialects::Sqlite.new(version: Adapters::Sqlite::VERSION),
                   settings: { database: path }, memory: memory, url: url)
      end

      def self.postgres(url)
        Target.new(adapter_class: Adapters::Postgres, dialect: Dialects::Postgres::INSTANCE,
                   settings: { url: url }, memory: false, url: url)
      end
    end
  end
end
