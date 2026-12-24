# frozen_string_literal: true

module Boto
  class Job
    # The typed params of a job, by the rules of an endpoint, with the ones that identify it kept apart.
    class Params < Boto::Params
      NO_VALUES = {}.freeze
      COMMA = ","
      UNSERIALIZABLE_TYPES = [Boto::Attachment, Boto::FormFile].freeze

      def initialize
        super
        @identifying = []
      end

      def initialize_copy(source)
        super
        @definitions = @definitions.dup
        @identifying = @identifying.dup
      end

      def declare(name, type, identifying: true, **)
        raise ArgumentError, "#{name} cannot be #{type}: it does not survive a JSON round trip" if unserializable?(type)

        super(name, type, **)
        @identifying << name.to_sym if identifying
        self
      end

      # Checks the keys, coerces every declared param and reports failures without the received values.
      def coerce(hash, job:) = coerce_with(hash, job:, text: false)

      # The values come from a command line: strings read as query params, and a list is split by commas.
      def coerce_text(hash, job:) = coerce_with(hash, job:, text: true)

      # Time keeps only milliseconds across JSON: the dumper of Boto::Types::Scalar does that.
      def dump(values)
        definitions.to_h do |definition|
          value = values[definition.name]
          [definition.key, value.nil? ? nil : definition.type.dump(value)]
        end
      end

      def load(json_hash, job:) = coerce(json_hash, job:)

      def identifying(values) = values.slice(*@identifying)

      def required? = definitions.any?(&:required)

      private

      def coerce_with(hash, job:, text:)
        input = hash.to_h { |key, value| [key.to_s, value] }
        reject_unknown!(input, job)
        return call(path: NO_VALUES, query: text_values(input), body: NO_VALUES) if text

        call(path: NO_VALUES, query: NO_VALUES, body: input)
      rescue Boto::Error::Unprocessable => e
        raise InvalidParams.new(job, e.errors)
      end

      def text_values(input)
        input.to_h { |key, value| [key, list_key?(key) ? value.split(COMMA) : value] }
      end

      def list_key?(key) = definitions.any? { it.key == key && it.list }

      def unserializable?(type)
        [type].flatten.any? { UNSERIALIZABLE_TYPES.include?(it) }
      end

      def reject_unknown!(input, job)
        unknown = input.keys.find { |key| !names.include?(key.to_sym) }
        return if unknown.nil?

        raise InvalidParams.new(job, [{ param: unknown, message: "is not a param of this job" }])
      end
    end
  end
end
