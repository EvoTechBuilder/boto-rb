# frozen_string_literal: true

module Boto
  module Web
    # Builds, once, the class a template runs in: the base class, the helpers, and each compiled ERB as a method.
    # Requests only instantiate it; evaluating the code per request would make YJIT compile the template every time.
    module CodeClass
      def self.build(base, helpers:, codes:, file:)
        Class.new(base).tap do |klass|
          helpers.each { klass.include(it) }
          codes.each { |name, code| klass.class_eval(method_source(name, code), file, 0) }
        end
      end

      # ERB returns binary source when the Ruby code of a template has accented text; every template is UTF-8.
      def self.method_source(name, code) = "def #{name}\n#{code}\nend\n".force_encoding(Encoding::UTF_8)
      private_class_method :method_source
    end
  end
end
