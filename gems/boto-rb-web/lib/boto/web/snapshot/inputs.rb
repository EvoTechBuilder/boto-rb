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

        # Walks the inputs and then the params without joining them: restore and dump run on every action.
        def self.each_item(klass, &)
          klass.definition.inputs.each_value(&)
          klass.params.definitions.each(&) if klass.respond_to?(:params)
        end

        def self.restore(klass, dumped)
          restored = {}
          each_item(klass) { |item| restored[item.name] = coerce_value(item, dumped.fetch(item.name.to_s)) }
          restored
        end

        # The values as the snapshot's "i" holds them: each one dumped by its type, nil when missing.
        def self.dump(instance)
          dumped = {}
          each_item(instance.class) { dumped[_1.name.to_s] = dump_value(instance, _1) }
          dumped
        end

        # A child's data-inputs: its inputs, and its model's state when the parent binds it (given has its name).
        def self.child_dump(instance, given)
          dumped = dump(instance)
          model = instance.class.definition.model_name
          return dumped unless model && given.key?(model)

          dumped.merge(model.to_s => dump_value(instance, instance.class.definition.states.fetch(model)))
        end

        def self.dump_value(instance, item)
          value = instance.public_send(item.name)
          value.nil? ? nil : item.type.dump(value)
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
          item = find_item(klass, name)
          return errors << { path: name, message: "is not a prop" } unless item

          coerced[item.name] = coerce_value(item, value)
        rescue Boto::Types::Invalid => e
          errors.concat(e.errors.map { |error| error.merge(path: Boto::Types.join_path(name, error[:path])) })
        end

        # The model is given like an input, but it is the state the parent's value is written to.
        def self.find_item(klass, name)
          items(klass).find { |candidate| candidate.name.to_s == name } || model_state(klass, name)
        end

        def self.model_state(klass, name)
          model = klass.definition.model_name
          klass.definition.states.fetch(model) if model && model.to_s == name
        end
      end
    end
  end
end
