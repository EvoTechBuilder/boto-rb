# frozen_string_literal: true

module Boto
  module Storage
    # Contract of a storage provider. Subclasses declare their options and implement
    # write, open, exist? and delete per key; keys, types and URLs are handled by Handle.
    class Service
      COMMON_OPTIONS = %i[prefix url_expires_in path].freeze
      DEFAULT_URL_EXPIRES_IN = 300
      DEFAULT_PATH = "/_boto/storage"
      INVALID_PATH = "storage service path must start with /, got %s"
      NOT_IMPLEMENTED = "%s must implement %s"
      MISSING_OPTION = "storage service %s is missing the option %s"
      UNKNOWN_OPTION = "storage service %s has an unknown option %s"
      INVALID_PREFIX = "storage service prefix must be a valid key prefix, got %s"
      INVALID_EXPIRES_IN = "storage service url_expires_in must be an Integer > 0, got %s"
      DUPLICATE_TYPE = "storage service type %s is already registered"
      UNKNOWN_TYPE = "unknown storage service type %s"

      class << self
        def options(required: [], optional: [])
          @required_options = required.freeze
          @optional_options = (COMMON_OPTIONS | optional).freeze
        end

        # Only services that resolve paths (Disk) use the project folder; the others ignore it.
        def build(name:, project_dir: nil, **options) = new(name:, **options)

        def required_options = @required_options || []

        def optional_options = @optional_options || COMMON_OPTIONS

        # The registry lives on Service itself, whichever subclass calls register or lookup.
        def register(type_name, klass)
          raise ArgumentError, format(DUPLICATE_TYPE, type_name) if Service.registry.key?(type_name)

          Service.registry = Service.registry.merge(type_name => klass).freeze
        end

        def lookup(type_name)
          Service.registry.fetch(type_name) { raise UnknownService, format(UNKNOWN_TYPE, type_name) }
        end

        attr_writer :registry

        def registry = @registry || {}.freeze
      end

      attr_reader :name, :prefix, :url_expires_in, :path

      def initialize(name:, **options)
        @name = name
        check_options!(options)
        @options = options.freeze
        @prefix = options[:prefix]
        @url_expires_in = options.fetch(:url_expires_in, DEFAULT_URL_EXPIRES_IN)
        @path = options.fetch(:path, DEFAULT_PATH)
        check_prefix!
        check_url_expires_in!
        check_path!
      end

      def write(_key, _io, content_type:, checksum:)
        raise NotImplementedError, format(NOT_IMPLEMENTED, self.class, __method__)
      end

      def open(_key)
        raise NotImplementedError, format(NOT_IMPLEMENTED, self.class, __method__)
      end

      def exist?(_key)
        raise NotImplementedError, format(NOT_IMPLEMENTED, self.class, __method__)
      end

      def delete(_key)
        raise NotImplementedError, format(NOT_IMPLEMENTED, self.class, __method__)
      end

      def option(key) = @options[key]

      private

      def check_options!(options)
        missing = self.class.required_options - options.keys
        raise ArgumentError, format(MISSING_OPTION, @name, missing.first) unless missing.empty?

        unknown = options.keys - self.class.required_options - self.class.optional_options
        raise ArgumentError, format(UNKNOWN_OPTION, @name, unknown.first) unless unknown.empty?
      end

      def check_prefix!
        return if @prefix.nil? || (@prefix.is_a?(String) && Key::PREFIX.match?(@prefix))

        raise ArgumentError, format(INVALID_PREFIX, @prefix.inspect)
      end

      def check_url_expires_in!
        return if @url_expires_in.is_a?(Integer) && @url_expires_in.positive?

        raise ArgumentError, format(INVALID_EXPIRES_IN, @url_expires_in.inspect)
      end

      def check_path!
        return if @path.is_a?(String) && @path.start_with?("/")

        raise ArgumentError, format(INVALID_PATH, @path.inspect)
      end
    end
  end
end
