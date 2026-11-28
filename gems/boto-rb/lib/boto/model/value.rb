# frozen_string_literal: true

module Boto
  class Model
    # Value semantics shared by every model: equality by fields, hashing, copies with changes and inspect.
    module Value
      def with(**changes)
        self.class.new(**Associations.copy_values(self, changes).merge(changes))
      end

      def ==(other)
        other.class == self.class && other.to_h == to_h
      end

      def eql?(other)
        other.class == self.class && other.to_h.eql?(to_h)
      end

      def hash
        [self.class, to_h].hash
      end

      def inspect
        "#<#{self.class.name} #{to_h.map { |key, value| "#{key}=#{value.inspect}" }.join(" ")}>"
      end
    end
  end
end
