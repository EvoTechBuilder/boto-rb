# frozen_string_literal: true

module Boto
  class Model
    # Turns the names used in a declaration into class and column names.
    module Naming
      module_function

      def camelize(word) = word.to_s.split("_").map(&:capitalize).join

      def underscore(name) = name.gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase

      def singular(word)
        word = word.to_s
        return "#{word.delete_suffix("ies")}y" if word.end_with?("ies")
        return word if word.end_with?("ss")

        word.delete_suffix("s")
      end
    end
  end
end
