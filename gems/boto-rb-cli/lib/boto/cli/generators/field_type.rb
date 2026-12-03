# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # The type part of "name:type": a word, its {...} arguments (string{120}, decimal{10,2}) and the [...] of a list.
      class FieldType < Data.define(:word, :options, :list)
        REFERENCES = "references"
        LIST = /\A\[(.+)\]\z/
        ELEMENT = /\A([a-z][a-z0-9_]*)(?:\{(\d+(?:,\d+)?)\})?\z/
        # The arguments each word takes, in the order they are written.
        ARGUMENT_NAMES = { "string" => %i[size], "decimal" => %i[precision scale] }.freeze

        # Returns nil when the text is not a type, or its arguments do not fit the word.
        def self.parse(text)
          list = LIST.match(text)
          match = ELEMENT.match(list ? list[1] : text)
          return unless match

          word, digits = match.captures
          options = digits ? arguments(word, digits) : {}
          return if options.nil? || (list && (options.any? || word == REFERENCES))

          new(word: word, options: options, list: !list.nil?)
        end

        # Maps "120" to size, and "10,2" to precision and scale.
        def self.arguments(word, digits)
          names = ARGUMENT_NAMES[word]
          values = digits.split(",").map(&:to_i)
          return unless names&.size == values.size

          names.zip(values).to_h.freeze
        end

        def references? = word == REFERENCES
      end
    end
  end
end
