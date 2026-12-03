# frozen_string_literal: true

module Boto
  class Configuration
    # The upload settings of a project: the largest body and the file types its forms accept (see FormFile).
    class Uploads
      attr_reader :max_size

      def initialize
        @max_size = DEFAULT_UPLOAD_MAX_SIZE
        @extra_types = {}
        @file_type_sets = {}
      end

      def declare_max_size(max_size)
        raise ArgumentError, UPLOAD_SIZE_MESSAGE unless max_size.is_a?(Integer) && max_size.positive?
        if RACK_MULTIPART_LIMIT && max_size > RACK_MULTIPART_LIMIT
          raise ArgumentError, format(RACK_LIMIT_MESSAGE, max_size:, limit: RACK_MULTIPART_LIMIT)
        end

        @max_size = max_size
      end

      # A MIME type Marcel does not know; repeating the same type is a mistake, as with api_version.
      def declare_type(mime, signature:, offset:, check:, extensions:)
        raise ArgumentError, "file_type #{mime} already declared" if @extra_types.key?(mime)

        @extra_types[mime] = FormFile::ExtraType.new(mime: mime, signature: signature, offset: offset,
                                                     check: check, extensions: extensions)
      end

      def declare_set(name, types)
        key = name.to_sym
        raise ArgumentError, "file_types :#{key} already declared" if @file_type_sets.key?(key)

        @file_type_sets[key] = Array(types).map(&:to_s).freeze
      end

      # Built on each call, so types declared after a set still count. Raises if a set names an unknown type.
      def type_registry
        registry = FormFile::TypeRegistry.new(extra_types: @extra_types.values, sets: @file_type_sets)
        @file_type_sets.each_key { |name| registry.resolve(name) }
        registry
      end
    end
  end
end
