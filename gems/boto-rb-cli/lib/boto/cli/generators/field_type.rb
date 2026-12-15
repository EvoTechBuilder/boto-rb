# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # The type part of "name:type": a word, its {...} arguments (string{120}, decimal{10,2}, file{image/png}) and the
      # [...] of a list.
      class FieldType < Data.define(:word, :options, :list)
        REFERENCES = "references"
        FILE = "file"
        ATTACHMENT = "attachment"
        LIST = /\A\[(.+)\]\z/
        ELEMENT = /\A([a-z][a-z0-9_]*)(?:\{([^{}]*)\})?\z/
        DIGITS = /\A\d+(?:,\d+)?\z/
        MIME_TYPE = %r{\A[a-z0-9][a-z0-9.+-]*/[a-z0-9][a-z0-9.+-]*\z}
        # The arguments each word takes, in the order they are written.
        ARGUMENT_NAMES = { "string" => %i[size], "decimal" => %i[precision scale] }.freeze

        # Returns nil when the text is not a type, or its arguments do not fit the word.
        def self.parse(text)
          list = LIST.match(text)
          match = ELEMENT.match(list ? list[1] : text)
          return unless match

          word, argument_text = match.captures
          options = argument_text ? arguments(word, argument_text) : {}
          return if options.nil? || (list && (options.any? || word == REFERENCES))

          new(word: word, options: options, list: !list.nil?)
        end

        # Maps "120" to size, "10,2" to precision and scale, and "image/png,image/jpeg" to the file types.
        def self.arguments(word, text)
          return file_types(text) if word == FILE
          return unless DIGITS.match?(text)

          names = ARGUMENT_NAMES[word]
          values = text.split(",").map(&:to_i)
          return unless names&.size == values.size

          names.zip(values).to_h.freeze
        end

        def self.file_types(text)
          types = text.split(",", -1)
          return unless types.any? && types.all? { MIME_TYPE.match?(it) }

          { types: types.freeze }.freeze
        end

        def references? = word == REFERENCES
      end
    end
  end
end
