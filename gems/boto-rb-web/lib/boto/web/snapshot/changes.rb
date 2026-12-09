# frozen_string_literal: true

module Boto
  module Web
    class Snapshot
      # The browser's changes go through the state writers, so they get the same coercion as the server's own writes.
      module Changes
        def self.apply(instance, changed)
          errors = changed.flat_map { |name, value| apply_one(instance, name.to_s, value) }
          raise InvalidInput.new(errors) if errors.any?
        end

        def self.apply_one(instance, name, value)
          state = instance.class.definition.states.each_value.find { |item| item.name.to_s == name }
          return [{ path: name, message: "is not a state" }] unless state
          raise ReadonlyViolation, "#{name} is readonly" if state.readonly

          instance.public_send("#{name}=", value)
          []
        rescue Boto::Types::Invalid => e
          return reset_to_default(instance, state) if state&.store

          e.errors.map { |error| error.merge(path: Boto::Types.join_path(name, error[:path])) }
        end

        # A stored value (local, session, cookie) comes from the browser: one that does not convert gives the default.
        def self.reset_to_default(instance, state)
          instance.public_send("#{state.name}=", state.default_value)
          []
        end
      end
    end
  end
end
