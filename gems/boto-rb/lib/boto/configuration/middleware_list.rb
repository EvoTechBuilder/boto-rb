# frozen_string_literal: true

module Boto
  class Configuration
    # The middlewares a project declares in its config files, in the order the app wraps them.
    class MiddlewareList
      def initialize
        @classes = []
      end

      # Checks the whole list before anything is added, so a failed call leaves the list as it was.
      def add(classes)
        validate!(classes)
        @classes.concat(classes)
      end

      # Pairs of [klass, options] in the order the app wraps them; options are empty for now.
      def to_pairs = @classes.map { |klass| [klass, NO_OPTIONS] }.freeze

      private

      def validate!(classes)
        raise ArgumentError, MIDDLEWARE_LIST_MESSAGE unless classes.is_a?(Array) && !classes.empty?

        classes.each { |klass| validate_class!(klass) }
        all = @classes + classes
        duplicate = all.find { |klass| all.count(klass) > 1 }
        raise ArgumentError, format(MIDDLEWARE_DUPLICATE_MESSAGE, klass: duplicate.inspect) if duplicate
      end

      def validate_class!(klass)
        return if klass.is_a?(Class) && klass < Boto::Middleware

        raise ArgumentError, format(MIDDLEWARE_CLASS_MESSAGE, klass: klass.inspect)
      end
    end
  end
end
