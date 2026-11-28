# frozen_string_literal: true

module Boto
  class Botofile
    # Options declared in one scope (the solution or a project block), each at most once.
    class Settings
      VALUE_OPTIONS = { ids: IDS, database: DATABASES }.freeze

      def initialize(path)
        @path = path
        @values = {}
      end

      def declare(option, value, line)
        allowed = VALUE_OPTIONS.fetch(option)
        invalid!("#{option} declared twice", line) if @values.key?(option)
        invalid!("#{option}: must be one of #{allowed.join(", ")}", line) unless allowed.include?(value)
        @values[option] = value
        nil
      end

      def declare_generators(options, line)
        invalid!("generators declared twice", line) if @values.key?(:generators)
        @values[:generators] = normalize_generators(options, line)
        nil
      end

      def to_h
        @values.dup.freeze
      end

      def invalid!(message, line)
        ::Boto::Botofile.invalid!(@path, line, message)
      end

      private

      def normalize_generators(options, line)
        invalid!("generators must be a Hash", line) unless ::Hash === options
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
