# frozen_string_literal: true

module Boto
  class Credentials
    # Deep copies of the credentials data: Symbol keys and frozen (freeze_copy), or plain again (thaw).
    module Tree
      def self.freeze_copy(value)
        case value
        when Hash then value.to_h { |key, item| [key.to_s.to_sym, freeze_copy(item)] }.freeze
        when Array then value.map { |item| freeze_copy(item) }.freeze
        else value.frozen? ? value : value.dup.freeze
        end
      end

      def self.thaw(value)
        case value
        when Hash then value.to_h { |key, item| [key, thaw(item)] }
        when Array then value.map { |item| thaw(item) }
        else value.dup
        end
      end
    end
  end
end
