# frozen_string_literal: true

module Boto
  module Web
    class Snapshot
      # The inputs of a snapshot: a component's inputs, and a view's params (they are read the same way).
      # A child's refresh sends its inputs again, coerced by the same types.
      module Inputs
        def self.items(klass)
          inputs = klass.definition.inputs.values
          klass.respond_to?(:params) ? inputs + klass.params.definitions : inputs
        end

        def self.restore(klass, dumped)
          items(klass).to_h { |item| [item.name, coerce_value(item, dumped.fetch(item.name.to_s))] }
        end

        # A missing value stays nil, as the constructor leaves it.
        def self.coerce_value(item, value) = value.nil? ? nil : item.type.coerce(value)

        def self.coerce(klass, given)
          errors = []
          values = given.each_with_object({}) do |(name, value), coerced|
            coerce_one(klass, name.to_s, value, coerced, errors)
          end
          raise InvalidInput.new(errors) if errors.any?

          values
        end

        def self.coerce_one(klass, name, value, coerced, errors)
          item = items(klass).find { |candidate| candidate.name.to_s == name }
          return errors << { path: name, message: "is not an input" } unless item

          coerced[item.name] = coerce_value(item, value)
        rescue Boto::Types::Invalid => e
          errors.concat(e.errors.map { |error| error.merge(path: Boto::Types.join_path(name, error[:path])) })
        end
      end
    end
  end
end
