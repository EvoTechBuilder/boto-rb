# frozen_string_literal: true

module Boto
  module Web
    # Builds, once, the class a template runs in: the base class, the helpers, and each compiled ERB as a method.
    # Requests only instantiate it; evaluating the code per request would make YJIT compile the template every time.
    module CodeClass
      def self.build(base, helpers:, codes:, file:)
        Class.new(base).tap do |klass|
          helpers.each { klass.include(_1) }
          codes.each { |name, code| klass.class_eval("def #{name}\n#{code}\nend\n", file, 0) }
        end
      end
    end
  end
end
