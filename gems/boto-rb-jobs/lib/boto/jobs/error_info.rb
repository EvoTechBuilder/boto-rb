# frozen_string_literal: true

module Boto
  module Jobs
    # What a failed job keeps of its exception: never the message, which may carry data. Each field is cut to its
    # column's size, so PostgreSQL does not refuse the write.
    class ErrorInfo < Data.define(:error_class, :code, :location)
      CLASS_SIZE = 255
      CODE_SIZE = 128
      LOCATION_SIZE = 512

      def self.from(exception)
        new(error_class: cut(exception.class.name, CLASS_SIZE),
            code: cut(code_of(exception), CODE_SIZE),
            location: cut(exception.backtrace&.first, LOCATION_SIZE))
      end

      def self.code_of(exception)
        exception.code if exception.is_a?(Boto::Job::Failed)
      end

      def self.cut(text, size)
        text&.slice(0, size)
      end

      # The three columns, in the order the queue writes them.
      def binds = [error_class, code, location]
    end
  end
end
