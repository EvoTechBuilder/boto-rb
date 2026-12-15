# frozen_string_literal: true

module Boto
  class Botofile
    # Options declared in one scope (the solution or a project block), each at most once.
    class Settings
      VALUE_OPTIONS = { ids: IDS, database: DATABASES }.freeze
      IGNORE_OPTION = :ignore
      PATH_OPTIONS = (::Boto::Project::DEFAULT_PATHS.keys + [IGNORE_OPTION]).freeze
      MIGRATIONS_OPTION = :migrations
      # Migrations are the one code-free kind allowed under a reserved folder (db/).
      MIGRATIONS_ROOT = "db"
      # "." would make the project folder itself a root; ".." and "" (a//b) point elsewhere.
      INVALID_SEGMENTS = ["..", ".", ""].freeze

      def initialize(path)
        @path = path
        @values = {}
      end

      def declare(option, value, line)
        allowed = VALUE_OPTIONS.fetch(option)
        invalid!("#{option} declared twice", line) if @values.key?(option)
        invalid!("#{option}: must be one of #{allowed.join(', ')}", line) unless allowed.include?(value)
        @values[option] = value
        nil
      end

      def declare_generators(options, line)
        invalid!("generators declared twice", line) if @values.key?(:generators)
        @values[:generators] = normalize_generators(options, line)
        nil
      end

      def declare_paths(options, line)
        invalid!("paths declared twice", line) if @values.key?(:paths)
        invalid!("paths must be a Hash", line) unless options.is_a?(::Hash)
        @values[:paths] = normalize_paths(options, line)
        nil
      end

      def declare_time_zone(name, database, line)
        invalid!("time_zone declared twice", line) if @values.key?(:time_zone)
        @values[:time_zone] = time_zone_name(name, "time_zone", line)
        @values[:database_time_zone] = time_zone_name(database, "database", line) unless database.nil?
        nil
      end

      def to_h
        @values.dup.freeze
      end

      def invalid!(message, line)
        ::Boto::Botofile.invalid!(@path, line, message)
      end

      private

      def normalize_paths(options, line)
        options.each { |option, value| check_path(option, value, line) }
        check_distinct_folders(options, line)
        options.to_h { |option, value| [option, frozen_path(value)] }.freeze
      end

      def check_path(option, value, line)
        invalid!(%(unknown paths option "#{option}"), line) unless PATH_OPTIONS.include?(option)
        return check_ignore(value, line) if option == IGNORE_OPTION

        invalid!("paths #{option}: must be a String", line) unless value.is_a?(::String)
        check_folder(option, value, line)
      end

      def check_ignore(value, line)
        invalid!("paths ignore: must be a list of folders", line) unless value.is_a?(::Array) && value.all?(::String)
        value.each { |folder| check_relative(IGNORE_OPTION, folder, line) }
      end

      def check_folder(option, folder, line)
        check_relative(option, folder, line)
        invalid!(%(paths #{option}: "#{folder}" is a reserved folder), line) if reserved?(option, folder)
      end

      def check_relative(option, folder, line)
        segments = folder.split(::Boto::Project::PATH_SEPARATOR)
        absolute = folder.start_with?(::Boto::Project::PATH_SEPARATOR)
        return if !segments.empty? && !absolute && (segments & INVALID_SEGMENTS).empty?

        invalid!(%(paths #{option}: "#{folder}" must be a relative folder inside the project), line)
      end

      def reserved?(option, folder)
        first = folder.split(::Boto::Project::PATH_SEPARATOR).first
        return false if option == MIGRATIONS_OPTION && first == MIGRATIONS_ROOT

        ::Boto::Project::RESERVED_DIRS.include?(first)
      end

      # Two kinds on one folder would load the same namespace twice; defaults count, so models: "schemas" clashes.
      def check_distinct_folders(options, line)
        roots = ::Boto::Project::DEFAULT_PATHS.merge(options.except(IGNORE_OPTION))
        clash = roots.group_by { |_option, folder| folder }.values.find { |pairs| pairs.size > 1 }
        return unless clash

        names = clash.map(&:first).join(" and ")
        invalid!(%(paths #{names} use the same folder "#{clash.first.last}"), line)
      end

      def frozen_path(value)
        return value.map { |folder| folder.dup.freeze }.freeze if value.is_a?(::Array)

        value.dup.freeze
      end

      def time_zone_name(value, option, line)
        invalid!("#{option}: must be a String", line) unless value.is_a?(::String)
        ::Boto::TimeZone.find(value)
        value.dup.freeze
      rescue ::Boto::TimeZone::UnknownError => e
        invalid!(e.message, line)
      end

      def normalize_generators(options, line)
        invalid!("generators must be a Hash", line) unless options.is_a?(::Hash)
        options.each { |option, value| check_generator(option, value, line) }
        options.dup.freeze
      end

      def check_generator(option, value, line)
        invalid!(%(unknown generators option "#{option}"), line) unless GENERATOR_OPTIONS.include?(option)
        return if BOOLEAN_VALUES.include?(value)

        invalid!("generators #{option}: must be true or false", line)
      end
    end
  end
end
