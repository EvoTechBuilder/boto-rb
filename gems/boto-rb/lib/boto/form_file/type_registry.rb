# frozen_string_literal: true

require "marcel"

module Boto
  class FormFile
    # The file types an app accepts: extra types declared in config/app.rb and named sets of types.
    # Immutable once built; resolve turns a set name or a list of types into the final list.
    class TypeRegistry
      WILDCARD_PATTERN = %r{\A[\w.+-]+/\*\z}
      NO_SETS = "none"
      UNKNOWN_SET_MESSAGE = "unknown file type set %<name>s (defined: %<defined>s)"
      UNKNOWN_TYPE_MESSAGE = "unknown file type %<type>s; declare it with app.file_type"
      EMPTY_MESSAGE = "types: must not be empty"

      attr_reader :extra_types

      def initialize(extra_types: [], sets: {})
        @extra_types = extra_types.dup.freeze
        @extra_mimes = @extra_types.map(&:mime).freeze
        @sets = sets.transform_values { |types| types.map(&:to_s).freeze }.freeze
        freeze
      end

      def resolve(types)
        list = types.is_a?(Symbol) ? set_named(types) : Array(types)
        raise ArgumentError, EMPTY_MESSAGE if list.empty?

        list.each { |type| check_known!(type.to_s) }
        list.map(&:to_s).freeze
      end

      private

      def set_named(name)
        @sets.fetch(name) { raise ArgumentError, unknown_set_message(name) }
      end

      def unknown_set_message(name)
        format(UNKNOWN_SET_MESSAGE, name: name.inspect, defined: @sets.empty? ? NO_SETS : @sets.keys.join(", "))
      end

      def check_known!(type)
        return if known?(type)

        raise ArgumentError, format(UNKNOWN_TYPE_MESSAGE, type: type.inspect)
      end

      def known?(type)
        WILDCARD_PATTERN.match?(type) || Marcel::TYPE_EXTS.key?(type) || @extra_mimes.include?(type)
      end

      DEFAULT = new.freeze
    end
  end
end
